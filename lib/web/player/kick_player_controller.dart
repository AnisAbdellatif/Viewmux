import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../../domain/live_delivery.dart';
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
  double position = 0;
  double duration = 0;
  ({double start, double end})? bufferedRange;
  List<IvsQuality> qualities = const [];
  IvsQuality? quality;
  bool autoQuality = true;
  bool _activity = true;
  bool statsOpen = false;

  // Catch-up: a fresh load settles 5-8 s behind live, mostly buffer. We speed
  // up gently until latency reaches _target, then drop back to 1x. If that
  // runs the buffer dry (a stall), the target is raised above where it
  // stalled, so it learns this connection's floor instead of looping.
  /// The viewer's choice of latency target, in seconds. Remembered across
  /// visits in localStorage, like the other web-only player settings.
  static const latencyTargets = [1.0, 2.0, 3.0, 5.0];
  static const _targetKey = 'viewmux.latencyTarget';
  static const _defaultTarget = 1.0;
  double latencyTarget = _readTarget();
  static double _readTarget() {
    final v = double.tryParse(
      web.window.localStorage.getItem(_targetKey) ?? '',
    );
    return v != null && latencyTargets.contains(v) ? v : _defaultTarget;
  }

  static const _warmup = 8; // ticks (1 s each) of start-up wobble to skip
  static const _engageAbove = 1.0; // s over target, sustained
  static const _minBuffer = 1.0; // s; below this, hold 1x
  final _delivery = LiveDelivery();
  bool get deliveryWarning => _delivery.warning;
  late double _target = latencyTarget;
  double _lastLatency = 0;
  int _ticksSincePlay = 0, _driftTicks = 0;
  bool catchingUp = false;

  /// The speed catch-up is applying (1 when it is not).
  double catchRate = 1;

  /// The viewer's choice. Catch-up only runs at 1x; any other speed is theirs.
  static const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  double speed = 1;

  bool get isVod => _stream.isVod;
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
      if (!api.isSupported) {
        throw StateError('This browser cannot play IVS streams.');
      }
      final p = _player = api.create(
        wasmWorker: '$ivsBase/amazon-ivs-wasmworker.min.js',
        wasmBinary: '$ivsBase/amazon-ivs-wasmworker.min.wasm',
      );
      p.attachHTMLVideoElement(video);
      p.setLiveLowLatencyEnabled(!_stream.isVod);
      p.setRebufferToLive(!_stream.isVod);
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
    // A recording reloaded after an error picks up where it was, not at 0.
    final resumeAt = s.isVod ? position : 0.0;
    _delivery.update(DateTime.now(), active: false, struggling: false);
    _stream = s;
    bufferedRange = null;
    final p = _player!;
    _started = true;
    _target = latencyTarget;
    _resetCatchUp();
    p.load(s.playbackUrl.toString());
    if (resumeAt > 0) p.seekTo(resumeAt);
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
    final was = state;
    state = p.getState();
    final api = _api!;
    if (catchingUp &&
        was == api.state('PLAYING') &&
        state == api.state('BUFFERING')) {
      _target = math.max(_target, _lastLatency + 1.5);
      _resetCatchUp();
    }
    // Sped up until it ran out of buffer: the edge is reached, so go back to 1x.
    if (speed > 1 &&
        was == api.state('PLAYING') &&
        state == api.state('BUFFERING')) {
      setSpeed(1);
    }
    if (state == api.state('PLAYING')) {
      _attempt = 0;
      reconnecting = false;
    } else if (_started && state == api.state('ENDED') && isVod) {
      // A recording that reached its end has ended; nothing to reconnect to.
      ended = true;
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
    bufferedRange = null;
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
    } on WebKickException catch (e) {
      ended = true;
      // A recording that can no longer be resolved is an error, not an end:
      // Replay would seek a player with nothing loaded.
      if (isVod) error = '$e';
      reconnecting = false;
      notifyListeners();
    } on Object {
      _scheduleReconnect();
    }
  }

  /// "Stream ended" Retry.
  void retry() {
    if (isVod && ended && error == null && _player != null) {
      ended = false;
      seek(0);
      _player!.play();
      return;
    }
    _retry?.cancel();
    _retry = null;
    ended = false;
    error = null;
    _attempt = 0;
    reconnecting = true;
    bufferedRange = null;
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
    // State events were not reaching _onState (state stayed empty, which also
    // kept catch-up from ever starting), so the poll reconciles them.
    if (p.getState() != state) _onState();
    var changed = false;
    if (isVod) {
      final pos = p.getPosition().toDouble();
      final dur = p.getDuration().toDouble();
      final buf = _readBuffered(p);
      if ((pos - position).abs() >= 0.25 ||
          dur != duration ||
          buf != bufferedRange) {
        position = pos;
        duration = dur.isFinite ? dur : 0;
        bufferedRange = buf;
        changed = true;
      }
    } else {
      final l = p.getLiveLatency().toDouble();
      final active =
          !ended &&
          !reconnecting &&
          error == null &&
          (state == _api?.state('PLAYING') || buffering) &&
          quality != null;
      final estimate = active ? p.getBandwidthEstimate() : 0;
      changed = _delivery.update(
        DateTime.now(),
        active: active,
        struggling:
            estimate > 0 &&
            estimate < (quality?.bitrate ?? 0) &&
            p.getBufferDuration() < 2,
      );
      _catchUp(p, l);
      if ((l - latency).abs() >= 0.1) {
        latency = l;
        changed = true;
      }
    }
    // The browser can mute or change volume behind our back.
    if (p.isMuted() != muted || (p.getVolume() - volume).abs() > 0.01) {
      _sync();
    } else if (changed) {
      notifyListeners();
    }
  }

  ({double start, double end})? _readBuffered(IvsPlayer p) {
    if (reconnecting ||
        error != null ||
        state.isEmpty ||
        state == _api?.state('IDLE')) {
      return null;
    }
    final raw = p.getBuffered();
    if (raw == null) return null;
    final start = raw.start.toDouble();
    final end = raw.end.toDouble();
    if (!start.isFinite || !end.isFinite || end <= start) return null;
    return (start: start, end: end);
  }

  void _resetCatchUp() {
    _ticksSincePlay = _driftTicks = 0;
    catchingUp = false;
    catchRate = 1;
    _player?.setPlaybackRate(speed);
  }

  void _catchUp(IvsPlayer p, double l) {
    _lastLatency = l;
    if (l <= 0 || speed != 1 || state != _api?.state('PLAYING')) return;
    if (++_ticksSincePlay <= _warmup) return;
    final excess = l - _target;
    // A playable backlog is not a failure. Only Go live skips it.
    if (!catchingUp) {
      // Sustained, so one slow segment does not trigger it.
      _driftTicks = excess > _engageAbove ? _driftTicks + 1 : 0;
      if (_driftTicks >= 3) {
        catchingUp = true;
        _driftTicks = 0;
      }
    } else if (excess <= 0) {
      catchingUp = false;
      catchRate = 1;
      p.setPlaybackRate(1);
      notifyListeners();
    }
    if (!catchingUp) return;
    final thin = p.getBufferDuration() < _minBuffer;
    final rate = thin
        ? 1.0
        : (excess > 5
              ? 1.5
              : excess > 2
              ? 1.25
              : 1.1);
    p.setPlaybackRate(rate);
    if (rate != catchRate) {
      catchRate = rate;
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
    if (p == null || isVod) return;
    _resetCatchUp();
    p.load(_stream.playbackUrl.toString());
    p.play();
  }

  /// A recording only: a broadcast has nowhere to seek to.
  void seek(double seconds) {
    final p = _player;
    if (p == null || !isVod) return;
    final upper = duration > 0 ? duration : double.infinity;
    final target = seconds.clamp(0.0, upper).toDouble();
    ended = false;
    position = target;
    p.seekTo(target);
    notifyListeners();
  }

  void setSpeed(double v) {
    speed = v;
    // A different pace changes the latency on purpose: measure it afresh.
    _resetCatchUp();
    notifyListeners();
  }

  void setLatencyTarget(double v) {
    latencyTarget = _target = v;
    web.window.localStorage.setItem(_targetKey, '$v');
    _resetCatchUp();
    notifyListeners();
  }

  void toggleStats() {
    statsOpen = !statsOpen;
    notifyListeners();
  }

  static String clock(double s) {
    if (!s.isFinite || s <= 0) return '0:00';
    final totalSeconds = s.floor();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds'
        : '$minutes:$seconds';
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
      if (isVod) ('Position', '${clock(position)} / ${clock(duration)}'),
      ('Player', 'Amazon IVS ${p.getVersion()}'),
      ('Session', p.getSessionId()),
      ('Quality', '${q.name} · ${q.codecs}'),
      (
        'Video size',
        '${p.getVideoWidth()}x${p.getVideoHeight()} @ ${q.framerate} fps',
      ),
      ('Display size', '${p.getDisplayWidth()}x${p.getDisplayHeight()}'),
      ('Rendition bitrate', mbps(q.bitrate)),
      ('Average bitrate', mbps(p.getAverageBitrate())),
      ('Bandwidth estimate', mbps(p.getBandwidthEstimate())),
      if (!isVod)
        ('Live latency', '${p.getLiveLatency().toStringAsFixed(1)} s behind'),
      (
        'Buffer health',
        '${p.getBufferDuration().toStringAsFixed(1)} s forward',
      ),
      ('Dropped frames', '$dropped / $decoded'),
      ('State', p.getState()),
      if (!isVod)
        (
          'Latency target',
          '${_target.toStringAsFixed(1)} s${catchingUp ? ' · catching up' : ''}',
        ),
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
      try {
        p.pause();
        p.delete();
      } on Object {
        // Still silence the element below, whatever the player did.
      }
    }
    // The wasm player may hold the element's media alive past delete().
    video
      ..pause()
      ..removeAttribute('src')
      ..load();
    if (web.document.fullscreenElement != null) {
      web.document.exitFullscreen().toDart.ignore();
    }
    video.remove();
    super.dispose();
  }
}
