import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../config.dart';
import '../data/web_kick_api.dart';
import 'ivs_interop.dart';
import 'ivs_loader.dart';

/// Owns the IVS player, its `<video>` element and everything the controls
/// show. Widgets only read it and call its methods.
final class KickPlayerController extends ChangeNotifier {
  KickPlayerController({required WebKickStream initial, required this.resolve})
    : _stream = initial;

  /// Resolves the channel again (fresh token). Throws [WebKickException] when
  /// the channel is offline.
  final Future<WebKickStream> Function() resolve;

  final web.HTMLVideoElement video = web.HTMLVideoElement()
    ..playsInline = true
    ..style.width = '100%'
    ..style.height = '100%'
    ..style.objectFit = 'contain'
    ..style.backgroundColor = 'black'
    // Lets pointer events reach Flutter's controls instead of the <video>.
    ..style.pointerEvents = 'none';

  static const goLiveAfter = 8.0;

  WebKickStream _stream;
  IvsApi? _api;
  IvsPlayer? _player;
  final _listeners = <(String, JSFunction)>[];
  Timer? _poll, _hide, _retry;
  StreamSubscription<web.Event>? _fsSub;
  bool _disposed = false, _started = false;
  int _attempt = 0;

  String state = '';
  bool muted = false;
  bool needsUnmute = false;
  bool menuOpen = false;
  bool fullscreen = false;
  bool ended = false;
  bool reconnecting = false;
  String? error;
  double volume = 1;
  double latency = 0;
  List<IvsQuality> qualities = const [];
  IvsQuality? quality;
  bool autoQuality = true;
  bool _activity = true;
  bool statsOpen = false;

  bool get paused => state == _api?.state('READY');
  bool get buffering => reconnecting || state == _api?.state('BUFFERING');
  bool get behindLive => latency > goLiveAfter;
  bool get controlsVisible =>
      _activity || paused || menuOpen || needsUnmute || ended || error != null;

  Future<void> start() async {
    _fsSub = web.EventStreamProviders.fullscreenChangeEvent
        .forTarget(web.document)
        .listen((_) {
          fullscreen = web.document.fullscreenElement != null;
          notifyListeners();
        });
    try {
      final api = _api = await loadIvs();
      if (_disposed) return;
      if (!api.isSupported) throw StateError('This browser cannot play IVS streams.');
      final p = _player = api.create(
        wasmWorker: '$ivsBase/amazon-ivs-wasmworker.min.js',
        wasmBinary: '$ivsBase/amazon-ivs-wasmworker.min.wasm',
      );
      p.attachHTMLVideoElement(video);
      p.setLiveLowLatencyEnabled(true);
      p.setRebufferToLive(true);
      _listen(api.event('ERROR'), (_) => _onError());
      _listen(api.event('QUALITY_CHANGED'), (_) => _syncQuality());
      _listen(api.event('AUDIO_BLOCKED'), (_) => _blocked());
      _listen(api.event('PLAYBACK_BLOCKED'), (_) => _blocked());
      for (final s in ['READY', 'PLAYING', 'BUFFERING', 'IDLE', 'ENDED']) {
        _listen(api.state(s), (_) => _onState());
      }
      _poll = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      _loadStream(_stream);
    } on Object catch (e) {
      error = e.toString();
      notifyListeners();
    }
  }

  void _listen(String name, void Function(JSAny?) fn) {
    final js = fn.toJS;
    _player!.addEventListener(name, js);
    _listeners.add((name, js));
  }

  void _loadStream(WebKickStream s) {
    _stream = s;
    final p = _player!;
    _started = true;
    p.load(s.playbackUrl.toString());
    p.setMuted(needsUnmute ? true : muted);
    p.play();
  }

  // Browsers refuse autoplay with sound: fall back to muted and say so.
  void _blocked() {
    final p = _player;
    if (p == null) return;
    needsUnmute = true;
    p.setMuted(true);
    p.play();
    _sync();
  }

  void _onState() {
    final p = _player;
    if (p == null) return;
    state = p.getState();
    final api = _api!;
    if (state == api.state('PLAYING')) {
      _attempt = 0;
      reconnecting = false;
    } else if (_started &&
        (state == api.state('IDLE') || state == api.state('ENDED'))) {
      _scheduleReconnect();
    }
    if (state == api.state('READY')) _syncQuality();
    _sync();
  }

  // The player only goes IDLE on a fatal error, which _onState handles; a
  // 404 on the playlist means the channel is gone, so don't loop on it.
  void _onError() {
    if (_player?.getState() == _api?.state('IDLE')) _onState();
  }

  void _scheduleReconnect() {
    if (_disposed || _retry != null || ended) return;
    reconnecting = true;
    final delay = Duration(seconds: math.min(30, 1 << math.min(_attempt, 5)));
    _attempt++;
    _retry = Timer(delay, _resolveAndLoad);
  }

  Future<void> _resolveAndLoad() async {
    _retry = null;
    try {
      final s = await resolve();
      if (_disposed) return;
      _loadStream(s);
    } on WebKickException {
      ended = true;
      reconnecting = false;
      notifyListeners();
    } on Object {
      _scheduleReconnect();
    }
  }

  /// "Stream ended" Retry.
  void retry() {
    _retry?.cancel();
    _retry = null;
    ended = false;
    error = null;
    _attempt = 0;
    reconnecting = true;
    notifyListeners();
    if (_player == null) {
      unawaited(start());
    } else {
      unawaited(_resolveAndLoad());
    }
  }

  void _tick() {
    final p = _player;
    if (p == null) return;
    var changed = false;
    final l = p.getLiveLatency().toDouble();
    if ((l - latency).abs() >= 0.1) {
      latency = l;
      changed = true;
    }
    // The browser can mute or change volume behind our back.
    if (p.isMuted() != muted || (p.getVolume() - volume).abs() > 0.01) {
      _sync();
    } else if (changed) {
      notifyListeners();
    }
  }

  void _syncQuality() {
    final p = _player;
    if (p == null) return;
    qualities = p.getQualities().toDart;
    quality = p.getQuality();
    autoQuality = p.isAutoQualityMode();
    notifyListeners();
  }

  void _sync() {
    final p = _player;
    if (p != null) {
      muted = p.isMuted();
      volume = p.getVolume().toDouble();
      autoQuality = p.isAutoQualityMode();
    }
    notifyListeners();
  }

  void togglePlay() {
    final p = _player;
    if (p == null) return;
    paused ? p.play() : p.pause();
  }

  void unmute() {
    needsUnmute = false;
    _player?.setMuted(false);
    _sync();
  }

  void toggleMute() {
    if (needsUnmute) return unmute();
    _player?.setMuted(!muted);
    _sync();
  }

  void setVolume(double v) {
    final p = _player;
    if (p == null) return;
    p.setVolume(v);
    if (v > 0 && muted) p.setMuted(false);
    needsUnmute = false;
    _sync();
  }

  /// Null selects Auto.
  void selectQuality(IvsQuality? q) {
    final p = _player;
    if (p == null) return;
    q == null ? p.setAutoQualityMode(true) : p.setQuality(q);
    _syncQuality();
  }

  // Reloading the same playlist starts at the live edge; this avoids guessing
  // at a seek target the typings do not document for live streams.
  void goLive() {
    final p = _player;
    if (p == null) return;
    p.load(_stream.playbackUrl.toString());
    p.play();
  }

  void toggleStats() {
    statsOpen = !statsOpen;
    notifyListeners();
  }

  /// Read on demand by the stats panel (once a second while open), never on
  /// the player's own tick: each getter crosses into the WASM player.
  /// Everything here is what the SDK or the `<video>` reports; nothing is
  /// derived or invented.
  List<(String, String)> stats() {
    final p = _player;
    if (p == null) return const [];
    String mbps(num bps) => '${(bps / 1e6).toStringAsFixed(2)} Mbps';
    final q = p.getQuality();
    final decoded = p.getDecodedFrames().toInt();
    final dropped = p.getDroppedFrames().toInt();
    return [
      ('Channel', _stream.slug),
      ('Player', 'Amazon IVS ${p.getVersion()}'),
      ('Session', p.getSessionId()),
      ('Quality', '${q.name} · ${q.codecs}'),
      ('Video size', '${p.getVideoWidth()}x${p.getVideoHeight()} @ ${q.framerate} fps'),
      ('Display size', '${p.getDisplayWidth()}x${p.getDisplayHeight()}'),
      ('Rendition bitrate', mbps(q.bitrate)),
      ('Average bitrate', mbps(p.getAverageBitrate())),
      ('Bandwidth estimate', mbps(p.getBandwidthEstimate())),
      ('Live latency', '${p.getLiveLatency().toStringAsFixed(1)} s behind'),
      ('Buffer health', '${p.getBufferDuration().toStringAsFixed(1)} s forward'),
      ('Dropped frames', '$dropped / $decoded'),
      ('State', p.getState()),
      if (p.getPlaybackRate() != 1) ('Speed', '${p.getPlaybackRate()}x'),
    ];
  }

  void toggleFullscreen() {
    if (web.document.fullscreenElement == null) {
      web.document.documentElement!.requestFullscreen().toDart.ignore();
    } else {
      web.document.exitFullscreen().toDart.ignore();
    }
  }

  void setMenuOpen(bool open) {
    menuOpen = open;
    pointerActivity();
  }

  /// Shows the controls and re-arms the three-second hide.
  void pointerActivity() {
    _activity = true;
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      _activity = false;
      notifyListeners();
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _hide?.cancel();
    _retry?.cancel();
    unawaited(_fsSub?.cancel());
    final p = _player;
    if (p != null) {
      for (final (name, fn) in _listeners) {
        p.removeEventListener(name, fn);
      }
      p.delete();
    }
    if (web.document.fullscreenElement != null) {
      web.document.exitFullscreen().toDart.ignore();
    }
    video.remove();
    super.dispose();
  }
}
