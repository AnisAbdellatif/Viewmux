import 'dart:async';

import '../domain/live_delivery.dart';

import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fvp/mdk.dart' as mdk;

import '../data/repositories/playback_log.dart';
import '../domain/models/cache_limit.dart';
import '../domain/models/delivery_stats.dart';
import '../domain/models/media_ref.dart';
import '../domain/models/media_track.dart';
import '../domain/models/playback_event.dart';
import '../domain/models/preferences.dart';
import '../domain/models/resolved_video.dart';
import 'playback_stats.dart';
import 'screen_wake.dart';
import 'shared_cache_budget.dart';

/// What the player is currently doing, for the UI to switch on.
/// One entry of [FvpPlayer.seekTrace].
typedef SeekMark = ({String label, int ms, int? positionMs, int? bufferedMs});

/// Caps at or below this are met by one connection, so the second one
/// libmdk can open (`http_multiple`) is left off.
const _singleFlowMbps = 25;

/// How long after a seek the trace keeps recording.
const _seekTraceSpan = Duration(seconds: 15);

enum PlaybackPhase { idle, opening, buffering, playing, paused, ended, failed }

@visibleForTesting
bool canSeekInPacketBuffer({
  required int targetMs,
  required int positionMs,
  required int bufferedMs,
  required int minAheadMs,
}) =>
    targetMs > positionMs &&
    targetMs - positionMs < bufferedMs &&
    targetMs - positionMs + minAheadMs <= bufferedMs;

/// How far behind the broadcast's real edge a rewound player is.
///
/// Not `_liveEdge - position`: while rewound that is only how far libmdk has
/// read ahead of the playhead (about the buffer), because the rewound
/// playlist's end is the proxy's newest recording, which the demuxer has not
/// reached. The broadcast moves one second per second, so the gap is what it
/// was at the start ([rewoundBy]) plus the wall time since, less what was
/// played; a stall or a pause widens it, a faster rate narrows it.
@visibleForTesting
Duration rewoundLag({
  required Duration rewoundBy,
  required Duration sinceOpen,
  required Duration played,
}) {
  final lag = rewoundBy + sinceOpen - played;
  return lag.isNegative ? Duration.zero : lag;
}

/// What the loopback HLS proxy offers the player, as functions so this layer
/// does not import the proxy itself.
final class ProxyHooks {
  const ProxyHooks({
    required this.updatePlayhead,
    required this.stats,
    required this.rewind,
    required this.capMbps,
  });

  /// The playhead of the recording behind a proxied playlist URL.
  final void Function(Uri playlist, Duration position) updatePlayhead;

  /// What was measured delivering it, or null when it is not one of the proxy's.
  final DeliveryStats? Function(Uri playlist) stats;

  /// A playlist URL that starts up to the given time before the live edge,
  /// or null when the proxy holds too little to offer one.
  final Future<Uri?> Function(Uri playlist, Duration back) rewind;

  /// The viewer's bandwidth cap in Mbit/s, or null; read when a video opens.
  final int? Function() capMbps;
}

/// Wraps libmdk's `Player` and exposes it as a listenable the UI can bind to.
///
/// fvp also ships a `video_player` implementation, but that API has no way to
/// attach a separate audio track. YouTube serves video and audio as distinct
/// DASH streams above 720p, so going through it would cap playback at the
/// muxed 720p format. libmdk takes the video as its main media and the audio
/// as an extra source for [mdk.MediaType.audio], which plays both together at
/// full quality.
final class FvpPlayer extends ChangeNotifier {
  FvpPlayer(
    this._sharedCacheBudget, {
    required PlaybackLog log,
    required int tabId,
    required ProxyHooks proxy,
  }) : _log = log,
       _tabId = tabId,
       _proxy = proxy {
    _configureGlobals();
    _attach();
  }

  final PlaybackLog _log;
  final int _tabId;
  final ProxyHooks _proxy;
  Stopwatch? _buffering;
  int _seekRequest = 0;

  // Where the time between a seek and the first moving frame goes, for the
  // playback probe: marks by name, and the ticker's position and buffer while
  // it runs. Cleared by every seek; nothing reads it in the app.
  final _seekTrace = <SeekMark>[];
  Stopwatch? _seekClock;

  // The seek whose native calls are running, if it is an uncached one: the
  // pre-roll's stall rule must not read that wait as a stalled buffer. A newer
  // seek replaces it, so an old one's cleanup cannot clear the new one's.
  int? _seekInFlight;
  bool _seekMoveMarked = false;

  List<SeekMark> get seekTrace => List.unmodifiable(_seekTrace);

  void _mark(String label, {int? positionMs, int? bufferedMs}) {
    final clock = _seekClock;
    if (clock == null || clock.elapsed > _seekTraceSpan) return;
    _seekTrace.add((
      label: label,
      ms: clock.elapsedMilliseconds,
      positionMs: positionMs,
      bufferedMs: bufferedMs,
    ));
  }

  void _event(
    PlaybackEvent event, {
    int? elapsedMs,
    int? targetMs,
    int? seekResult,
    bool? resumed,
  }) => _log.record(
    _tabId,
    event,
    site: _video?.site,
    live: _video?.isLive,
    positionMs: _position.inMilliseconds,
    bufferedMs: _buffered.inMilliseconds,
    elapsedMs: elapsedMs,
    targetMs: targetMs,
    seekResult: seekResult,
    resumed: resumed,
  );

  /// libmdk's shipped priority per platform. Naming a decoder the host does
  /// not have costs nothing, but omitting the right one silently drops
  /// playback onto the CPU.
  static const _videoDecoders = <String, List<String>>{
    'windows': ['MFT:d3d=11', 'D3D11', 'DXVA', 'CUDA', 'FFmpeg', 'dav1d'],
    'linux': ['VAAPI', 'CUDA', 'VDPAU', 'FFmpeg', 'dav1d'],
    'macos': ['VT', 'hap', 'FFmpeg', 'dav1d'],
  };
  static const _fallbackDecoders = ['FFmpeg', 'dav1d'];

  /// The priority list this platform will be asked to decode with, for the
  /// settings tab to show. What libmdk actually picked is reported per-video
  /// by [decoder].
  static List<String> videoDecoders({required bool hardware}) => hardware
      ? _videoDecoders[Platform.operatingSystem] ?? _fallbackDecoders
      : _fallbackDecoders;

  /// The scrubber only needs to look live, not be frame-accurate; libmdk has
  /// no position stream, so this polls.
  static const _tick = Duration(milliseconds: 200);

  /// The ticker's period for a tab nobody is looking at: its position, buffer
  /// and ranges cost three native calls a tick, for a bar that is not drawn.
  static const _backgroundTick = Duration(seconds: 1);

  /// What a hidden tab reads ahead, at most. Its sound keeps playing, so this
  /// is a cushion rather than nothing; the visible tab keeps the user's window.
  static const _backgroundReadAhead = Duration(seconds: 8);

  /// [mdk.SeekFlag.defaultFlags] less `inCache` — that is, `fromStart` and
  /// `keyFrame`.
  ///
  /// `keyFrame` is what makes a seek fast, and libmdk's header is blunt about
  /// the alternative: *"It's accurate seek without this flag. Accurate seek is
  /// slow and implies backward seek internally."* An accurate seek decodes
  /// every frame from the preceding key frame up to the exact target, which on
  /// a 4K60 stream is seconds of work and looks like one: the audio starts on
  /// time and the picture races after it, dropping frames until it catches up.
  /// The flag was lost by accident when `inCache` was removed, because the two
  /// arrived together inside `defaultFlags`.
  ///
  /// `inCache` is tried for forward seeks into the packet buffer, muxed or
  /// split. A plain seek flushes it: a probe of a 4K YouTube video saw 163 s of
  /// read-ahead drop to zero for a target inside it. Split audio and video
  /// might move one stream and freeze the other; the trace marks show it
  /// (unverified, listen for audio after a seek). Backward seeks use the
  /// demuxer's retained ranges, if any.
  static const _seekFlags = mdk.SeekFlag(
    mdk.SeekFlag.fromStart | mdk.SeekFlag.keyFrame,
  );

  /// Kept clear of the very end when clamping a seek.
  ///
  /// A forward `keyFrame` seek fails outright — the header says "permission
  /// denied" — when no key frame exists after the target, which is exactly
  /// what dragging the scrubber to the far right asks for. Landing a couple of
  /// seconds short is what every player does anyway.
  static const _endMargin = Duration(seconds: 2);

  /// How early a backward seek may land before [_landBackwardSeek] corrects
  /// it: about one key-frame interval is what key-frame seeking costs anyway.
  static const _backwardSeekSlack = Duration(seconds: 1);

  /// How long [_landBackwardSeek] waits for libmdk to report the first landing.
  static const _backwardSeekSettle = Duration(seconds: 2);

  /// How far before the target the corrective forward seek aims.
  static const _keyFrameLead = Duration(milliseconds: 100);

  /// How far a broadcast may drift behind the newest data read before the
  /// player jumps back to the live edge.
  ///
  /// libmdk is already told to drop old packets rather than accumulate delay,
  /// so this is a backstop for the case where playback loses ground anyway —
  /// a long stall, or a machine that could not keep up for a while.
  static const maxLiveLag = Duration(seconds: 5);

  /// What a Kick broadcast may hold ahead of the picture. libmdk's own
  /// default, and what fvp's `lowLatency: 1` leaves in place.
  static const _kickLiveBufferMax = Duration(seconds: 4);
  static const _kickLiveBufferMin = Duration(seconds: 2);

  /// Catch-up, the desktop twin of the web player's: a broadcast that has
  /// settled further behind its newest data than the latency target is played
  /// a little fast until it is back, then returns to 1x. It must be sustained
  /// ([_catchUpEngageAfter]) so one slow segment does not trigger it, and the
  /// start-up wobble is skipped ([_catchUpWarmup]). If catching up runs the
  /// stream dry, the target is raised above where it stalled, so a connection
  /// that cannot hold the viewer's choice settles instead of looping. Kick
  /// only; loss of delivery is handled by the reconnect watchdog.
  static const _catchUpWarmup = Duration(seconds: 8);
  static const _catchUpEngageAfter = Duration(seconds: 3);
  static const _catchUpEngageAbove = Duration(seconds: 1);
  static const _catchUpStallMargin = Duration(milliseconds: 1500);

  /// Two jumps cannot happen closer together than this, so a jump that fails
  /// to recover cannot turn into a loop of jumps.
  /// A broadcast paused longer than this is reopened at its edge on resume.
  static const _livePauseResync = Duration(seconds: 3);
  static const _liveJumpCooldown = Duration(seconds: 5);

  /// The speeds offered, matching what every web player settled on.
  static const playbackRates = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  /// How long a pre-roll may hold playback before it gives up and plays
  /// anyway. Without it a region that never fills — a dead connection, a
  /// stream that stops serving — would leave the video paused for good.
  static const _prebufferTimeout = Duration(seconds: 12);

  /// Ticks of a completely flat buffer that end a pre-roll early.
  ///
  /// The hold pauses the player, and if libmdk's demuxer turned out not to
  /// read ahead while paused the buffer would never reach the threshold and
  /// every seek would sit out the full timeout. Two seconds of no progress at
  /// all says waiting is pointless, whatever the reason.
  static const _prebufferStallTicks = 10;

  /// Disjoint cached regions libmdk retains. Not a size: seeking to an
  /// uncached spot adds a range, overlapping ones merge, and the oldest are
  /// evicted. Enough that a few jumps around a video all stay held.
  static const _cacheRanges = 8;

  static bool _globalsConfigured = false;

  /// Replaced on every [open]. Not final, and deliberately so — see
  /// [_recreatePlayer].
  mdk.Player _player = mdk.Player();
  final _subscriptions = <StreamSubscription<Object?>>[];

  Timer? _ticker;
  int _openGeneration = 0;
  PlaybackPhase _phase = PlaybackPhase.idle;
  ResolvedVideo? _video;
  VideoTrack? _track;
  AudioTrack? _audio;
  Duration _position = Duration.zero;

  /// The position when a broadcast first moved. libmdk may count from the
  /// stream's own timestamps rather than from zero, so the wall-clock anchor
  /// is taken relative to this, not assumed to be zero.
  Duration? _wallBase;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  List<CachedRange> _bufferedRanges = const [];
  final SharedCacheBudget _sharedCacheBudget;
  int _cacheTabs = 1;
  CacheLimit _cacheLimit = const CacheLimit();
  int _readAheadMs = 0;
  Duration _effectiveStartBuffer = Preferences.defaultStartBuffer;
  Duration _startBuffer = Preferences.defaultStartBuffer;

  /// Read by [open], so a change applies to the next video opened.
  bool hardwareDecoding = true;
  double _playbackRate = 1;
  double? _aspectRatio;
  bool _resumeAfterPrebuffer = false;
  DateTime? _prebufferDeadline;
  int _prebufferIdleTicks = 0;
  bool _prebufferDrained = false;
  bool _isLive = false;

  /// The newest point read from a broadcast. libmdk reports a live stream's
  /// duration as how much it has read so far, which makes this the live edge
  /// as far as the player can see it.
  Duration _liveEdge = Duration.zero;
  DateTime? _lastLiveJump;
  DateTime? _livePausedAt;

  /// How far behind the live edge a Kick broadcast was moved with [rewind],
  /// or null at the edge. While set, nothing here speeds playback up or jumps
  /// forward: those exist to hold a latency target, and a rewound viewer has
  /// asked for the opposite. Reset by every [open].
  Duration? _rewound;

  /// When the rewound playlist was opened, the wall-clock origin of
  /// [rewoundLag]; its playhead starts at zero. Null at the edge.
  DateTime? _rewoundAt;
  Duration _latencyTarget = Preferences.defaultKickLatencyTarget;
  Duration _target = Preferences.defaultKickLatencyTarget;
  DateTime? _catchUpFrom, _driftSince;
  bool _catchingUp = false;
  DateTime? _thinStallAt;
  final _delivery = LiveDelivery();
  bool get deliveryWarning => _delivery.warning;
  double _volume = 1;
  String? _decoder;
  String? _errorMessage;
  bool _disposed = false;

  /// How long a stream that should be playing may go without the position
  /// moving or any data arriving before it counts as a lost connection.
  /// Long enough to ride out FFmpeg's own `avio.reconnect` on a broadcast and
  /// a slow first segment, short enough that a dropout is not a mystery.
  static const _connectionTimeout = Duration(seconds: 12);

  /// A video this close to its end that stops has finished, not dropped.
  static const _endSlack = Duration(seconds: 2);

  bool _connectionLost = false;

  /// Set by [abandonReconnect], so an ended broadcast is not re-resolved
  /// every [_connectionTimeout] for as long as the tab stays open.
  bool _watchdogOff = false;
  String? _reconnectReason;
  DateTime? _starvedSince;

  /// Whether the current video has shown frames. A failure after that is the
  /// network or an expired link, not a stream that never worked — kept across
  /// reopens of the same video so a reconnect that fails keeps retrying.
  bool _everPlayed = false;

  /// How far back the "recent" stall figure looks.
  static const stallWindow = Duration(seconds: 30);
  // A tick that arrives later than this (app suspended, machine asleep) is
  // not counted as playback standing still.
  /// Five ticks: a longer gap between two ticks means the app was suspended,
  /// not that playback stood still.
  Duration get _maxStallStep => _period * 5;
  DateTime? _lastTickAt;
  Duration _stallTotal = Duration.zero;
  final Queue<({DateTime at, Duration length})> _stalls = Queue();

  /// Separate stalls, not ticks: a run of stalled ticks is one stall, ended by
  /// the first tick that is not. [_stallStarts] holds the recent ones.
  int _stallCount = 0, _autoLiveSeeks = 0;
  bool _inStall = false;
  final Queue<DateTime> _stallStarts = Queue();

  /// The native texture to paint, published by libmdk as it becomes available.
  ///
  /// This is a different notifier after every [open], because the inner
  /// `mdk.Player` is replaced each time — anything watching it has to rebind,
  /// which is what [openGeneration] is for.
  ValueListenable<int?> get textureId => _player.textureId;

  /// Increments on every [open]. Carried in the UI's state snapshot so a
  /// player swap always registers as a change, even when nothing else about
  /// the playback state differs.
  int get openGeneration => _openGeneration;

  PlaybackPhase get phase => _phase;
  ResolvedVideo? get video => _video;

  /// The quality currently playing.
  VideoTrack? get track => _track;

  /// The audio language currently playing.
  AudioTrack? get audio => _audio;
  Duration get position => _position;

  /// Zero for a live stream, which has no length.
  Duration get duration => _duration;

  /// How much is buffered ahead of [position], for the scrubber to show.
  ///
  /// This is libmdk's forward read-ahead, excluding any retained ranges
  /// behind the playhead. Always zero while live.
  Duration get buffered => _buffered;

  /// Every region libmdk is currently holding.
  ///
  /// Reported by the packet cache `demux.buffer.ranges` switches on, so this
  /// is empty until a video is playing with caching enabled — and stays empty
  /// on a live stream, which is deliberately not cached. After seeking about
  /// there is more than one, which is the whole reason the scrubber cannot
  /// draw this as a single stretch.
  List<CachedRange> get bufferedRanges => _bufferedRanges;

  /// Applies to the current recording as well as to the next one.
  set cacheLimit(CacheLimit value) {
    if (value == _cacheLimit) return;
    _cacheLimit = value;
    _applyCachePolicy();
  }

  void _updateCacheShare(int tabs) {
    if (_cacheTabs == tabs) return;
    _cacheTabs = tabs;
    if (_cacheLimit.megabytes != null) _applyCachePolicy();
  }

  /// How much must be held before decoding starts. Applies to what is
  /// playing now as well as to the next video.
  Duration get startBuffer => _startBuffer;

  set startBuffer(Duration value) {
    if (value == _startBuffer) return;
    _startBuffer = value;
    _applyCachePolicy();
  }

  /// True while this tab is not the one on screen. It plays on, but is read
  /// from and buffered lightly: a short read-ahead, one cached range, and a
  /// slower ticker. Memory otherwise grows with every playing tab times the
  /// cache window (measured: two 4K tabs added about 400 MB). Unverified
  /// whether libmdk frees ranges already held when the count drops; it stops
  /// adding them.
  bool get background => _background;

  set background(bool value) {
    if (value == _background) return;
    _background = value;
    _period = value ? _backgroundTick : _tick;
    if (_ticker != null) _startTicker();
    _applyCachePolicy();
  }

  bool _background = false;
  Duration _period = _tick;

  /// Playback speed, 1 being normal.
  ///
  /// Kept across a quality or audio change — those reopen the same video and
  /// should not quietly reset it — but back to normal whenever a *different*
  /// video is opened, which is what [open] does. Never applied to a live
  /// stream: playing a broadcast fast runs into the live edge and playing it
  /// slow falls behind until the jump-to-live fires.
  double get playbackRate => _playbackRate;

  set playbackRate(double value) {
    if (value == _playbackRate || _isLive) return;
    _playbackRate = value;
    _player.playbackRate = value;
    notifyListeners();
  }

  /// The viewer's choice of how far behind its newest data a Kick broadcast
  /// should sit. See [_catchUp].
  Duration get latencyTarget => _latencyTarget;

  set latencyTarget(Duration value) {
    if (value == _latencyTarget) return;
    _latencyTarget = _target = value;
    _resetCatchUp();
  }

  /// Playback is currently sped up to reach the latency target.
  bool get catchingUp => _catchingUp;

  /// See [_rewound].
  Duration? get rewound => _rewound;

  /// How much of the broadcast the proxy holds for [rewind]; zero when it is
  /// not keeping any.
  Duration get rewindAvailable {
    final track = _track;
    if (_video?.canRewind != true || track == null) return Duration.zero;
    return _proxy.stats(track.url)?.rewindAvailable ?? Duration.zero;
  }

  void _resetCatchUp() {
    _catchUpFrom = DateTime.now().add(_catchUpWarmup);
    _driftSince = null;
    if (!_catchingUp) return;
    _catchingUp = false;
    _player.playbackRate = 1;
    notifyListeners();
  }

  void _catchUp() {
    final from = _catchUpFrom;
    if (_video?.site != MediaSite.kick ||
        _rewound != null ||
        _phase != PlaybackPhase.playing ||
        from == null ||
        DateTime.now().isBefore(from)) {
      return;
    }
    if (_buffered < const Duration(seconds: 1)) {
      _driftSince = null;
      if (_catchingUp) {
        _catchingUp = false;
        _player.playbackRate = 1;
      }
      return;
    }
    final excess = liveLag - _target;
    if (!_catchingUp) {
      if (excess <= _catchUpEngageAbove) {
        _driftSince = null;
        return;
      }
      final since = _driftSince ??= DateTime.now();
      if (DateTime.now().difference(since) < _catchUpEngageAfter) return;
      _catchingUp = true;
      _driftSince = null;
      notifyListeners();
    } else if (excess <= Duration.zero) {
      _catchingUp = false;
      _player.playbackRate = 1;
      notifyListeners();
      return;
    }
    _player.playbackRate = excess.inSeconds > 5
        ? 1.5
        : excess.inSeconds > 2
        ? 1.25
        : 1.1;
  }

  /// How far behind the live edge playback has drifted, or zero for a video.
  /// Rewound, it is measured against the broadcast's real edge, which libmdk
  /// cannot see (see [rewoundLag]); at the edge it is how far the playhead
  /// trails the newest data read.
  Duration get liveLag {
    if (!_isLive) return Duration.zero;
    if (_rewound case final by? when _rewoundAt != null) {
      return rewoundLag(
        rewoundBy: by,
        sinceOpen: DateTime.now().difference(_rewoundAt!),
        played: _position,
      );
    }
    final lag = _liveEdge - _position;
    return lag.isNegative ? Duration.zero : lag;
  }

  /// A broadcast in progress: nothing to scrub, and no end to run out.
  ///
  /// yt-dlp's answer, fixed for as long as the video is open. Deliberately
  /// *not* `mdk.Player.isLive`: see [_startTicker].
  bool get isLive => _isLive;
  double get volume => _volume;

  /// The decoder libmdk actually opened, e.g. `MFT`, `VAAPI`, `FFmpeg`.
  String? get decoder => _decoder;

  /// Display aspect ratio of the open stream, falling back to 16:9 until
  /// libmdk has parsed the video's dimensions.
  ///
  /// Read from a field rather than from `mediaInfo` on demand: this is used
  /// from a build method, and every `mediaInfo` access rebuilds the whole
  /// stream graph across the FFI boundary. [_readMediaInfo] keeps it current.
  double get aspectRatio => _aspectRatio ?? 16 / 9;

  String? get errorMessage => _errorMessage;

  /// Set when the stream has stalled or dropped and needs resolving again.
  /// The player cannot do that itself — fresh URLs come from the repository —
  /// so it only says so; `VideoLoader` reconnects. Cleared by [open].
  bool get connectionLost => _connectionLost;

  /// Why the last reconnect attempt failed, e.g. the channel being offline.
  String? get reconnectReason => _reconnectReason;

  set reconnectReason(String? value) {
    if (value == _reconnectReason) return;
    _reconnectReason = value;
    notifyListeners();
  }

  /// Gives up on reconnecting and leaves the player as it is — for a
  /// broadcast that has ended for good.
  void abandonReconnect() {
    if (!_connectionLost) return;
    _connectionLost = false;
    _reconnectReason = null;
    _watchdogOff = true;
    notifyListeners();
  }

  bool get isPlaying => _phase == PlaybackPhase.playing;
  bool get isBusy =>
      _phase == PlaybackPhase.opening || _phase == PlaybackPhase.buffering;
  bool get hasVideo => _video != null && _phase != PlaybackPhase.failed;

  /// libmdk's log level, overridable for diagnosis:
  /// `--dart-define=MDK_LOG=debug`.
  ///
  /// Errors only by default (warnings were routine noise); `info` and above narrate every
  /// packet. But when a stream refuses to open, the reason is *only* in
  /// libmdk's own log — the app sees a single `MediaStatus.invalid` bit and
  /// can say no more than "that stream could not be opened". Being able to
  /// turn the volume up without editing code is worth the six lines.
  static const _logLevelName = String.fromEnvironment(
    'MDK_LOG',
    defaultValue: 'error',
  );

  static void _configureGlobals() {
    if (_globalsConfigured) return;
    // libmdk's option is `log`; `logLevel` is not one, and was silently
    // ignored — fvp's own setup had left it at `all`.
    mdk.setGlobalOption(
      'log',
      const {'off', 'error', 'info', 'debug', 'all'}.contains(_logLevelName)
          ? _logLevelName
          : 'error',
    );

    // The level alone prints nothing. fvp's native plugin takes over libmdk's
    // log and forwards it to Dart, where it is dropped unless a handler is
    // installed — so without this `MDK_LOG=debug` was silent, and the one
    // place a refused stream explains itself never reached the console. fvp's
    // own `video_player` shim installs the same kind of handler.
    //
    // The level is also enforced here: the native side was observed still
    // delivering debug lines at the default `error`, so the option alone does
    // not keep the console quiet. `mdk.LogLevel` runs from least to most
    // verbose, so a message passes when it is no more verbose than the choice.
    final limit = mdk.LogLevel.values.firstWhere(
      (l) => l.name == _logLevelName,
      orElse: () => mdk.LogLevel.error,
    );
    mdk.setLogHandler((level, message) {
      if (limit == mdk.LogLevel.off || level.index > limit.index) return;
      debugPrint('mdk ${level.name}: ${message.trimRight()}');
    });
    _globalsConfigured = true;
  }

  void _attach() {
    _subscriptions
      ..add(_player.onStateChanged.listen(_onStateChanged))
      ..add(_player.onMediaStatus.listen(_onMediaStatus))
      ..add(_player.onEvent.listen(_onEvent));
    _player.volume = _volume;
  }

  /// Throws away the libmdk player and builds a fresh one.
  ///
  /// fvp's own `video_player` implementation creates a new `Player` per data
  /// source, and reusing one across media does not work: fvp completes the
  /// internal future that `updateTexture()` awaits only on the media-status
  /// edge *not-loaded → loaded*. A second media on the same player never
  /// crosses that edge, because the previous one left `loaded` set — so
  /// `updateTexture()` waits forever, no texture id is ever published, and the
  /// video area sits on a spinner.
  Future<void> _recreatePlayer() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    // dispose() has already discarded the player this was about to replace;
    // a second discard would hand fvp the same native player twice, and a
    // new one built now would belong to nobody.
    if (_disposed) return;

    _discard(_player);

    _player = mdk.Player();
    _attach();
  }

  /// Media given to a player being discarded that never had any; see
  /// [_discard]. Never loaded — the player is stopped and deleted first.
  static const _discardedMedia = 'viewmux:discarded';

  /// Stops [player] and has fvp free it: texture, native player and all.
  ///
  /// fvp's `dispose()` releases the texture and then awaits the video size —
  /// the future `updateTexture()` waits on — before it deletes the native
  /// player. That future settles only when media loads or fails, so a player
  /// discarded before it had a picture waited forever: one still opening
  /// when a second quality was picked or the tab was closed, and the empty
  /// one every tab starts with. None of those was ever deleted, and each kept
  /// its receive port open and everything its callbacks reach alive — this
  /// wrapper and its video included, through `open()` awaiting the texture.
  ///
  /// Changing the media is fvp's only other way to settle that future, so
  /// that is done once dispose is already waiting on it. The player is
  /// stopped, so libmdk only records the URL, and it is deleted a microtask
  /// later. Not done when there is a texture: the size was reported long
  /// ago, and dispose reads the future only after releasing the texture, so
  /// it would wait on the fresh one this would leave behind.
  static void _discard(mdk.Player player) {
    player.state = mdk.PlaybackState.stopped;
    final hasTexture = (player.textureId.value ?? -1) >= 0;
    player.dispose();
    if (hasTexture) return;
    // fvp settles the future only when the value changes.
    player.media = player.media.isEmpty ? _discardedMedia : '';
  }

  /// [playlist] replaces the track's URL for this open only — a rewound
  /// broadcast — and [rewoundBy] says how far back it starts.
  Future<void> open(
    ResolvedVideo video, {
    VideoTrack? track,
    AudioTrack? audio,
    Duration resumeAt = Duration.zero,
    bool autoplay = true,
    Uri? playlist,
    Duration? rewoundBy,
  }) async {
    final selected = track ?? video.defaultTrack;
    // Falls back to the original language rather than the loudest or first
    // track; see ResolvedVideo.audioFor.
    final selectedAudio = audio ?? video.audioFor(selected);
    // Switching quality twice in quick succession leaves the first open()
    // awaiting a player that no longer exists; only the newest may report.
    final generation = ++_openGeneration;
    await _recreatePlayer();
    if (_disposed || generation != _openGeneration) return;
    final player = _player;
    final previousId = _video?.id;
    _finishBuffering();
    final opening = Stopwatch()..start();
    _video = video;
    _track = selected;
    _audio = selectedAudio;
    _position = resumeAt;
    _duration = video.duration ?? Duration.zero;
    _buffered = Duration.zero;
    _bufferedRanges = const [];
    _aspectRatio = null;
    _resumeAfterPrebuffer = false;
    _prebufferDeadline = null;
    _prebufferDrained = false;
    // A quality or audio switch reopens the same video and keeps the speed;
    // anything else is a new video, which starts at normal.
    if (video.id != previousId) {
      _playbackRate = 1;
      _everPlayed = false;
      _resetStalls();
    }
    _connectionLost = false;
    _watchdogOff = false;
    _reconnectReason = null;
    _starvedSince = null;
    _isLive = video.isLive;
    _rewound = rewoundBy;
    _rewoundAt = rewoundBy == null ? null : DateTime.now();
    _liveEdge = Duration.zero;
    _lastLiveJump = null;
    _livePausedAt = null;
    _target = _latencyTarget;
    _catchingUp = false;
    _resetCatchUp();
    _decoder = null;
    _errorMessage = null;
    // Assigned rather than routed through _setPhase, which stays silent when
    // the phase is unchanged: opening a second video while the first is still
    // opening must still publish, or listeners keep the replaced player's
    // texture notifier.
    _phase = PlaybackPhase.opening;
    _event(PlaybackEvent.openStarted);
    _syncScreenWake();
    notifyListeners();

    player.videoDecoders = videoDecoders(hardware: hardwareDecoding);

    if (video.isLive) {
      // Position restarts at zero with every new player, so the wall-clock
      // anchor must be learned again from the next playlist served.
      video.wallClock?.restart();
      _wallBase = null;
      // A broadcast is watched for hours, and a connection that drops halfway
      // through should not end it. These are the same two options fvp's own
      // player sets on every network source.
      player.setProperty('avio.reconnect', '1');
      player.setProperty('avio.reconnect_delay_max', '7');
      // Start decoding on arrival rather than probing first. The same three
      // fvp sets for its own low-latency mode.
      player.setProperty('avformat.fflags', '+nobuffer');
      // Kick keeps the probe: with fpsprobesize=0 and 0.1 s of analysis the
      // demuxer starts audio before it knows the video's frame rate, and the
      // picture stutters until it has measured it (~2 s). A segment is 2 s and
      // arrives whole, so a normal probe costs no extra wait.
      // Unverified on a live channel.
      if (video.site != MediaSite.kick) {
        player.setProperty('avformat.fpsprobesize', '0');
        player.setProperty('avformat.analyzeduration', '100000');
      }
      if (video.site == MediaSite.kick) {
        // FFmpeg's HLS demuxer starts a live playlist three segments from
        // the end (`live_start_index` -3), which on Kick's 2–4 second
        // segments is up to twelve seconds of delay before anything else.
        // Plain: start at the newest finished segment. Low latency: the
        // playlist also lists the segments still being encoded (see
        // LowLatencyHlsProxy), and -2 starts at the first of those — the one
        // in progress now — keeping one entry back from the very last so the
        // first read is not the one that has barely begun. YouTube is left on
        // the default: its live segments are long and its edge is not the
        // problem being solved here.
        //
        // A rewound broadcast is a playlist of recorded segments that starts
        // where the viewer asked: 0 is its first entry.
        player.setProperty(
          'avformat.live_start_index',
          rewoundBy != null ? '0' : (video.isLowLatency ? '-2' : '-1'),
        );
      }
    } else {
      // Fetch the next segment on a second connection while the current one
      // is still arriving.
      //
      // FFmpeg's HLS demuxer otherwise pulls segments one at a time, and one
      // connection does not fill a link: measured on the same 103 MB of 4K
      // segments, one gave 34.4 Mbps, two 45.4, eight 59.4 — the path itself
      // is worth about 60. That is ordinary single-flow TCP rather than any
      // throttling, since HLS segments are not rate-limited. A second
      // connection is the whole of what FFmpeg offers here; going wider is
      // what yt-dlp's own downloader does, not something the demuxer can do.
      //
      // The default is "auto", so this is as much about making the choice the
      // same everywhere as about making it at all. Only for a video: at the
      // live edge there is no next segment to prefetch, and the broadcast
      // path is kept deliberately bare.
      //
      // Not under a low bandwidth cap: one connection reaches ~34 Mbps on the
      // path this was measured on, so below [_singleFlowMbps] the second only
      // splits the cap between two segments. That makes each arrive later, and
      // a seek waits behind the demuxer's blocking read of whichever is in
      // flight (a seek to a buffered 17 s took 6.6 s at 20 Mbps, 3.2 s with one
      // connection).
      final cap = _proxy.capMbps();
      player.setProperty(
        'avformat.http_multiple',
        cap != null && cap <= _singleFlowMbps ? '0' : '1',
      );
    }
    // The player is new every open, so it starts on libmdk's defaults and the
    // policy has to be reapplied rather than assumed to have survived. Same
    // for the speed, which a quality switch would otherwise silently drop.
    _sharedCacheBudget.update(_updateCacheShare, holdsVideo: !video.isLive);
    _applyCachePolicy();
    if (!video.isLive && _playbackRate != 1) {
      player.playbackRate = _playbackRate;
    }

    // Main media first, then the extra audio source — libmdk requires that
    // order. The external track does not appear in `mediaInfo.audio`, which
    // only describes the main media's container, so an empty audio list there
    // says nothing about whether sound is playing.
    player.media = (playlist ?? selected.url).toString();
    if (selectedAudio case final audio?) {
      player.setMedia(audio.url.toString(), mdk.MediaType.audio);
    }

    // libmdk's documented way to start somewhere other than zero: prepare at
    // the position, then set the state. Seeking after playback begins would
    // show a frame from the start of the video first.
    //
    // A live stream is prepared without a position instead. Position zero
    // there means the oldest segment YouTube still holds — up to an hour
    // behind — where a viewer opening a broadcast expects the live edge, and
    // that is where the HLS demuxer starts when nothing asks otherwise.
    unawaited(
      video.isLive
          ? player.prepare()
          : player.prepare(
              position: resumeAt.inMilliseconds,
              flags: _seekFlags,
            ),
    );
    player.state = autoplay
        ? mdk.PlaybackState.playing
        : mdk.PlaybackState.paused;
    _startTicker();

    final id = await player.updateTexture();
    if (_disposed || generation != _openGeneration) return;
    if (_phase == PlaybackPhase.failed) return;
    if (id < 0) {
      _fail('Could not open a video texture for that stream.');
    } else {
      _event(PlaybackEvent.openReady, elapsedMs: opening.elapsedMilliseconds);
    }
  }

  /// Decides what libmdk holds on to: a window around the playhead for a
  /// video, and as little as possible for a broadcast.
  ///
  /// `min` is passed explicitly and always. libmdk documents a negative `min`
  /// as "reset min, max and drop to their defaults", and the Dart binding
  /// defaults it to -1 — so `setBufferRange(max: x)` on its own silently
  /// throws the max away and restores the 4-second default.
  void _applyCachePolicy() {
    if (_isLive && _video?.site == MediaSite.kick) {
      // Kick needs a real buffer, not the drop-everything setting below. Its
      // segments are 2 seconds long and arrive whole, so a player that keeps
      // at most a key frame — or even caps at one second and drops the excess
      // (fvp's `lowLatency: 2`) — starves between segments: the picture
      // stutters and the audio cuts. Measured in the kick_player prototype;
      // `min: 0` with libmdk's default ceiling and no dropping played clean.
      // Twitch is served from the same AWS IVS stack and will want the same.
      //
      // `min` is not 0: libmdk resumes from a stall as soon as `min` is
      // buffered, so 0 meant resuming on the first packet, draining, and
      // stalling again at every segment boundary. Waiting for a cushion trades
      // a little latency for a clean refill. Unverified on a live channel.
      _player
        ..setProperty('demux.buffer.ranges', '0')
        ..setBufferRange(
          min: _kickLiveBufferMin.inMilliseconds,
          max: _kickLiveBufferMax.inMilliseconds,
        );
      return;
    }
    if (_isLive) {
      // A broadcast wants the opposite of a cache. `drop: true` with an
      // unbounded max is libmdk's documented low-latency setting: decode as
      // soon as data arrives, keep at most one key frame, and never let delay
      // accumulate. Retaining what has already aired would only add lag.
      _player
        ..setProperty('demux.buffer.ranges', '0')
        ..setBufferRange(min: 0, max: 0, drop: true);
      return;
    }

    final readAhead = _cacheLimit.readAhead(_track, _audio, tabs: _cacheTabs);
    var maxMs = readAhead?.inMilliseconds ?? 0;
    if (_background) {
      final limit = _backgroundReadAhead.inMilliseconds;
      // Zero is "unlimited", so it is capped too, not kept.
      if (maxMs == 0 || maxMs > limit) maxMs = limit;
    }

    // `min` is what libmdk waits for before it will decode anything, so on a
    // fresh video it is the pause before the picture appears — and the same
    // threshold again if playback later runs dry. Capped by the forward
    // bound, since waiting for more than the player is allowed to hold would
    // never be satisfied.
    final wanted = _startBuffer.inMilliseconds;
    final minMs = maxMs > 0 && wanted > maxMs ? maxMs : wanted;
    _readAheadMs = maxMs;
    _effectiveStartBuffer = Duration(milliseconds: minMs);

    _player
      // A finite window keeps no ranges behind the playhead. libmdk's range
      // cache has no size bound of its own: with it on, a tab retained
      // everything it had played (measured: ~110 s cached after 90 s of 4K,
      // three tabs past 3 GB at 100 s, never evicting). Off, three 4K tabs
      // sat at ~800 MB for as long as they were watched. The price is that
      // seeking back refetches (measured: ~1.4 s to resume). Only "unlimited"
      // asks to keep what has played.
      ..setProperty(
        'demux.buffer.ranges',
        readAhead == null ? '$_cacheRanges' : '0',
      )
      ..setBufferRange(min: minMs, max: maxMs);
  }

  /// A snapshot of everything the stats overlay shows.
  ///
  /// Built on demand rather than folded into the state published every tick:
  /// reading `mediaInfo` crosses into native and rebuilds the stream and
  /// metadata lists each time, which is far too much work to do five times a
  /// second for a panel that is almost always closed.
  PlaybackStats? stats() {
    final video = _video;
    if (video == null) return null;
    final info = _player.mediaInfo;
    final videoCodec = info.video?.firstOrNull?.codec;
    final audioCodec = info.audio?.firstOrNull?.codec;

    return PlaybackStats(
      videoId: video.id,
      isLive: _isLive,
      isLowLatency: video.isLowLatency,
      track: _track,
      audio: _audio,
      decoder: _decoder,
      stalledTotal: _stallTotal,
      stalledRecent: _stalls.fold(Duration.zero, (sum, e) => sum + e.length),
      autoLiveSeeks: _autoLiveSeeks,
      kickLive: _isLive && _video?.site == MediaSite.kick,
      stallCount: _stallCount,
      stallCountRecent: _stallStarts.length,
      stallWindow: stallWindow,
      decodedWidth: videoCodec?.width,
      decodedHeight: videoCodec?.height,
      // libmdk's codec frame_rate is derived from the stream timebase and
      // reads 120 on a 60 fps HLS stream; the track's own FRAME-RATE is exact.
      decodedFrameRate: _track?.fps?.toDouble() ?? videoCodec?.frameRate,
      pixelFormat: videoCodec?.formatName,
      container: info.format,
      // libmdk reports bits per second and updates it as it plays.
      measuredBitrateKbps: info.bitRate > 0 ? info.bitRate ~/ 1000 : null,
      // The main media is the video-only stream, so this describes the
      // attached audio track only when libmdk has parsed one.
      audioChannels: audioCodec?.channels,
      audioSampleRate: audioCodec?.sampleRate,
      playbackRate: _playbackRate,
      cachedRanges: _bufferedRanges,
      buffered: _buffered,
      position: _position,
      duration: _duration,
      liveLag: liveLag,
      wallClockLatency: switch (_wallBase) {
        // Not while rewound: the clock describes the live edge's playhead.
        final base? when _isLive && _rewound == null =>
          video.wallClock?.latency(_position - base),
        _ => null,
      },
      rewound: _rewound,
      delivery: switch (_track) {
        final track? => _proxy.stats(track.url),
        _ => null,
      },
      volume: _volume,
      cacheLimit: _cacheLimit,
      readAheadLimit: _readAheadMs == 0
          ? null
          : Duration(milliseconds: _readAheadMs),
    );
  }

  /// Jumps a broadcast back to the newest data read.
  ///
  /// Goes through the player directly rather than [seek], which refuses while
  /// live — that guard exists to stop arrow keys wandering into a rolling
  /// window, not to stop this.
  void goLive() {
    final video = _video;
    if (!_isLive || video?.site != MediaSite.kick) return;
    // A rewound broadcast is another playlist: the way back is reopening the
    // live one, whose playhead is then the edge.
    if (_rewound != null) {
      unawaited(_reopen(video!, track: _track, audio: _audio));
      return;
    }
    _resetCatchUp();
    _jumpToLive(manual: true);
  }

  /// Moves a Kick broadcast back by up to [back], as much as the proxy holds
  /// (see `LowLatencyHlsProxy.rewind`), by reopening on a playlist of what it
  /// recorded. Returns false when there is nothing to go back to.
  ///
  /// Reopening costs a moment of buffering, and a quality switch while
  /// rewound returns to the live edge. Unverified: that FFmpeg's HLS demuxer
  /// plays the growing playlist seamlessly across reloads, which the proxy
  /// tests cannot show.
  Future<bool> rewind(Duration back) async {
    final video = _video;
    final track = _track;
    if (video == null ||
        track == null ||
        !_isLive ||
        video.site != MediaSite.kick) {
      return false;
    }
    final url = await _proxy.rewind(track.url, back);
    if (url == null || _disposed || !identical(video, _video)) return false;
    final held = rewindAvailable;
    await open(
      video,
      track: track,
      audio: _audio,
      playlist: url,
      rewoundBy: held < back ? held : back,
    );
    return true;
  }

  void _jumpToLive({bool manual = false}) {
    final now = DateTime.now();
    final last = _lastLiveJump;
    if (!manual && last != null && now.difference(last) < _liveJumpCooldown) {
      return;
    }
    if (!manual) {
      _autoLiveSeeks++;
    }
    _lastLiveJump = now;
    _position = _liveEdge;
    unawaited(
      _player.seek(position: _liveEdge.inMilliseconds, flags: _seekFlags),
    );
  }

  /// Reopens the current video at a different quality, holding the viewer's
  /// place, their audio language and whether they were playing.
  Future<void> selectTrack(VideoTrack track) async {
    final video = _video;
    if (video == null || track.formatId == _track?.formatId) return;
    await _reopen(video, track: track, audio: _audio);
  }

  /// Reopens the current video with a different audio language, holding the
  /// viewer's place and quality.
  Future<void> selectAudio(AudioTrack audio) async {
    final video = _video;
    if (video == null || audio.formatId == _audio?.formatId) return;
    await _reopen(video, track: _track, audio: audio);
  }

  Future<void> _reopen(
    ResolvedVideo video, {
    VideoTrack? track,
    AudioTrack? audio,
  }) => open(
    video,
    track: track,
    audio: audio,
    resumeAt: _position,
    autoplay: isPlaying || _phase == PlaybackPhase.buffering,
  );

  void play() {
    if (_video == null) return;
    // An explicit play outranks a pre-roll: the viewer asking to watch now is
    // a better signal than the threshold they set once in settings.
    _resumeAfterPrebuffer = false;
    _prebufferDeadline = null;
    // Cheap insurance rather than a second bug waiting to happen: if anything
    // ever stops the ticker again, pressing play brings the clock back.
    // [_startTicker] cancels any existing timer first.
    _startTicker();
    // A paused broadcast stops reading ahead, so its live edge freezes with it
    // and nothing here can tell how far behind it fell. Resuming at the old
    // spot would play the gap; resolving again puts the viewer back at the edge
    // (and refreshes Kick's ten-minute token as well).
    final pausedAt = _livePausedAt;
    _livePausedAt = null;
    if (_isLive &&
        pausedAt != null &&
        DateTime.now().difference(pausedAt) > _livePauseResync &&
        !_connectionLost) {
      _connectionLost = true;
      notifyListeners();
      return;
    }
    _player.state = mdk.PlaybackState.playing;
  }

  void pause() {
    _resumeAfterPrebuffer = false;
    _prebufferDeadline = null;
    if (_isLive && _phase == PlaybackPhase.playing) {
      _livePausedAt ??= DateTime.now();
    }
    _player.state = mdk.PlaybackState.paused;
  }

  void togglePlayPause() => isPlaying ? pause() : play();

  Future<void> seek(Duration position) async {
    // A live stream reports no duration, so there is no scrubber and no
    // target to clamp against; seeking into YouTube's rolling window is a
    // separate feature, not something an arrow key should stumble into.
    if (_video == null || _isLive) return;
    final furthest = _duration > _endMargin
        ? _duration - _endMargin
        : _duration;
    final clamped = _duration > Duration.zero && position > furthest
        ? furthest
        : (position.isNegative ? Duration.zero : position);

    final generation = _openGeneration;
    final request = ++_seekRequest;
    final elapsed = Stopwatch()..start();
    final targetMs = clamped.inMilliseconds;
    _seekClock = elapsed;
    _seekInFlight = null;
    _seekTrace.clear();
    _seekMoveMarked = false;
    _mark('requested');
    _event(PlaybackEvent.seekRequested, targetMs: targetMs);

    bool isCurrent() =>
        !_disposed && generation == _openGeneration && request == _seekRequest;

    var result = -1;
    if (!_resumeAfterPrebuffer &&
        canSeekInPacketBuffer(
          targetMs: targetMs,
          positionMs: _player.position,
          bufferedMs: _player.buffered(),
          minAheadMs: _effectiveStartBuffer.inMilliseconds,
        )) {
      // libmdk looks up cached packets before applying the media start offset.
      result = await _player.seek(
        position: targetMs + _player.mediaInfo.startTime,
        flags: const mdk.SeekFlag(
          mdk.SeekFlag.from0 | mdk.SeekFlag.keyFrame | mdk.SeekFlag.inCache,
        ),
      );
      _mark('cachedSeekReturned:$result');
      if (!isCurrent()) return;
    }

    if (result < 0) {
      // Only an uncached landing needs the same pre-roll as a fresh video.
      if (_shouldPrebufferFor(clamped)) {
        _resumeAfterPrebuffer = true;
        _prebufferDeadline = DateTime.now().add(_prebufferTimeout);
        _prebufferIdleTicks = 0;
        _prebufferDrained = false;
        _player.state = mdk.PlaybackState.paused;
        _setPhase(PlaybackPhase.buffering);
        _mark('preRollArmed');
      }

      // Keep the scrubber at the requested position while the demuxer seeks.
      _position = clamped;
      notifyListeners();
      final from = _player.position;
      _seekInFlight = request;
      try {
        result = await _player.seek(position: targetMs, flags: _seekFlags);
        _mark('seekReturned:$result');
        if (!isCurrent()) return;
        if (result >= 0 && targetMs < from) {
          result = await _landBackwardSeek(targetMs, result, isCurrent);
        }
        if (!isCurrent()) return;
      } finally {
        if (_seekInFlight == request) _seekInFlight = null;
      }
      // The seek has returned, so the flush is behind us and `buffered` no
      // longer describes the position we left. Without this the pre-roll
      // could only release through the two-second stall rule when the buffer
      // never dipped below the threshold — 2 to 11 s of a frozen picture
      // measured with data already in hand.
      if (_resumeAfterPrebuffer && !_prebufferDrained) {
        _prebufferDrained = true;
        _mark('flushed');
      }
      // Ticks spent waiting on the seek itself were not a stalled buffer.
      _prebufferIdleTicks = 0;
    }
    _event(
      result < 0 ? PlaybackEvent.seekFailed : PlaybackEvent.seekCompleted,
      targetMs: targetMs,
      elapsedMs: elapsed.elapsedMilliseconds,
      seekResult: result,
    );
  }

  /// Moves a backward seek that landed far short of [targetMs] up to it.
  ///
  /// libmdk seeks backward when the target is behind the current position
  /// (observed, not documented), and FFmpeg's HLS demuxer answers a backward key-frame seek with the start
  /// of the segment holding the target, not the key frame before it — up to a
  /// whole segment early (10 s on a Kick recording, whose key frames are 2 s
  /// apart). A second, forward seek from there lands on the first key frame at
  /// the target instead. It must wait for libmdk's position to show the first
  /// landing: libmdk picks the direction from that position, and a stale one
  /// makes the second seek backward too.
  Future<int> _landBackwardSeek(
    int targetMs,
    int landing,
    bool Function() isCurrent,
  ) async {
    final landedMs = landing - _player.mediaInfo.startTime;
    if (landedMs + _backwardSeekSlack.inMilliseconds >= targetMs) {
      return landing;
    }
    final settle = Stopwatch()..start();
    while (_player.position > targetMs) {
      if (settle.elapsed > _backwardSeekSettle) {
        _mark('settleTimedOut');
        return landing;
      }
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (!isCurrent()) return landing;
    }
    _mark('settled', positionMs: _player.position);
    // A key frame exactly at the target can carry a decode time a frame or
    // two before it, which a forward seek to the target itself would skip.
    final second = await _player.seek(
      position: targetMs - _keyFrameLead.inMilliseconds,
      flags: _seekFlags,
    );
    _mark('secondSeekReturned:$second');
    return second < 0 ? landing : second;
  }

  /// Whether a seek to [target] should hold before resuming.
  ///
  /// Only when playback was actually running: seeking while paused already
  /// leaves the viewer in charge of when it starts.
  bool _shouldPrebufferFor(Duration target) {
    if (_effectiveStartBuffer <= Duration.zero) return false;
    if (!isPlaying && _phase != PlaybackPhase.buffering) return false;
    // Nothing to wait for near the end — the buffer can never reach the
    // threshold because there is not that much video left.
    if (_duration > Duration.zero &&
        _duration - target <= _effectiveStartBuffer) {
      return false;
    }
    return !_isHeldAt(target);
  }

  /// Whether [at] sits inside a cached region with enough beyond it to play
  /// from. A target one frame short of a region's end is cached in the
  /// bookkeeping sense and useless in every other.
  bool _isHeldAt(Duration at) => _bufferedRanges.any(
    (range) => at >= range.start && range.end - at >= _effectiveStartBuffer,
  );

  /// Lets playback go once the pre-roll has what it asked for, or once it has
  /// waited long enough that continuing to wait is the worse answer.
  void _releasePrebuffer() {
    _mark('released');
    _resumeAfterPrebuffer = false;
    _prebufferDeadline = null;
    _prebufferIdleTicks = 0;
    _prebufferDrained = false;
    _player.state = mdk.PlaybackState.playing;
  }

  set volume(double value) {
    _volume = value.clamp(0, 1);
    _player.volume = _volume;
    notifyListeners();
  }

  void stop() {
    _seekRequest++;
    _finishBuffering();
    _player.state = mdk.PlaybackState.stopped;
    _stopTicker();
    _video = null;
    _sharedCacheBudget.update(_updateCacheShare, holdsVideo: false);
    _track = null;
    _audio = null;
    _position = Duration.zero;
    _duration = Duration.zero;
    _buffered = Duration.zero;
    _bufferedRanges = const [];
    _aspectRatio = null;
    _resumeAfterPrebuffer = false;
    _prebufferDeadline = null;
    _prebufferDrained = false;
    _playbackRate = 1;
    _isLive = false;
    _liveEdge = Duration.zero;
    _lastLiveJump = null;
    _livePausedAt = null;
    _connectionLost = false;
    _reconnectReason = null;
    _starvedSince = null;
    _everPlayed = false;
    _resetStalls();
    _setPhase(PlaybackPhase.idle);
  }

  void _resetStalls() {
    _delivery.update(DateTime.now(), active: false, struggling: false);
    _thinStallAt = null;
    _lastTickAt = null;
    _stallTotal = Duration.zero;
    _stalls.clear();
    _autoLiveSeeks = 0;
    _stallCount = 0;
    _inStall = false;
    _stallStarts.clear();
  }

  /// Time the wall clock ran while the position did not, for a stream that
  /// should be moving. Measured here because libmdk exposes no dropped-frame
  /// counter; this is the closest thing the stack can honestly report, and it
  /// counts a starved buffer, not individual frames. Excludes the first load
  /// ([_everPlayed]) and the pre-roll hold, which are waits the viewer asked
  /// for.
  void _recordStall(bool advanced) {
    final now = DateTime.now();
    final last = _lastTickAt;
    _lastTickAt = now;
    while (_stalls.isNotEmpty &&
        now.difference(_stalls.first.at) > stallWindow) {
      _stalls.removeFirst();
    }
    while (_stallStarts.isNotEmpty &&
        now.difference(_stallStarts.first) > stallWindow) {
      _stallStarts.removeFirst();
    }
    final step = last == null ? null : now.difference(last);
    if (step == null ||
        advanced ||
        !_everPlayed ||
        _resumeAfterPrebuffer ||
        (_phase != PlaybackPhase.playing &&
            _phase != PlaybackPhase.buffering) ||
        step > _maxStallStep) {
      _inStall = false;
      return;
    }
    _stallTotal += step;
    _stalls.add((at: now, length: step));
    if (!_inStall) {
      _inStall = true;
      _stallCount++;
      _stallStarts.add(now);
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(_period, (_) {
      if (_disposed) return;
      // Liveness is not re-derived here. `mdk.Player.isLive` was consulted
      // once and turned ordinary videos into broadcasts: most YouTube videos
      // now play from an HLS playlist, since that is where the highest
      // bitrates are, and libmdk decides live-or-not when the stream is
      // prepared — which can be before the demuxer has read far enough to
      // find the `#EXT-X-ENDLIST` sitting at the end of a 150 KB playlist. It
      // guessed wrong intermittently, on a timing that depended on the
      // connection. yt-dlp states `live_status` outright and every video here
      // comes through it, so it is the only answer worth having.

      // Asked for only while the answer can still change. A video's length
      // and frame size are fixed once parsed; a broadcast's "duration" is the
      // live edge and never stops moving. See [_readMediaInfo] for why this
      // is worth guarding at all.
      final infoChanged = (_isLive || !_mediaInfoSettled) && _readMediaInfo();

      final position = Duration(milliseconds: _player.position);
      if (!_isLive &&
          _video?.site == MediaSite.kick &&
          position >= Duration.zero) {
        if (_track case final track?) {
          _proxy.updatePlayhead(track.url, position);
        }
      }
      final kickLive = _isLive && _video?.site == MediaSite.kick;
      final buffered = _isLive && !kickLive
          ? Duration.zero
          : Duration(milliseconds: _player.buffered());
      // Mapped straight off libmdk's own type rather than held: DurationRange
      // belongs to video_player_platform_interface, which reaches this project
      // only as one of fvp's transitive dependencies and has no business in
      // its API.
      final ranges = _isLive
          ? const <CachedRange>[]
          : [
              for (final range in _player.bufferedTimeRanges())
                (start: range.start, end: range.end),
            ];
      // Checked before the early return below, which would otherwise skip it
      // on a tick where the buffer had stopped growing — exactly when the
      // stall and deadline checks need to fire.
      if (_resumeAfterPrebuffer) {
        // The refill only counts once the buffer has been seen empty.
        //
        // Arming the hold does not flush anything: the seek is issued right
        // after and completes asynchronously, so for the first tick or two
        // `buffered` still describes the position we just left — comfortably
        // over the threshold. Releasing on that made the whole pre-roll a
        // no-op in the ordinary case, which is why it never masked anything.
        if (buffered < _effectiveStartBuffer && !_prebufferDrained) {
          _prebufferDrained = true;
          _mark('bufferDrained', positionMs: position.inMilliseconds);
        }
        _prebufferIdleTicks = buffered > _buffered
            ? 0
            : _prebufferIdleTicks + 1;
        final deadline = _prebufferDeadline;
        final filled = _prebufferDrained && buffered >= _effectiveStartBuffer;
        // Not gated on the drain: a buffer that never empties is one this
        // cannot reason about, and two seconds of no movement at all is
        // long enough to stop guessing.
        // Counted in time, not ticks: a hidden tab ticks slower.
        final stalled =
            _prebufferIdleTicks * _period.inMilliseconds >=
            _prebufferStallTicks * _tick.inMilliseconds;
        final late = deadline != null && DateTime.now().isAfter(deadline);
        if (((filled || stalled) && _seekInFlight == null) || late) {
          _mark(
            filled
                ? 'preRollFilled'
                : stalled
                ? 'preRollStalled'
                : 'preRollDeadline',
            positionMs: position.inMilliseconds,
            bufferedMs: buffered.inMilliseconds,
          );
          _releasePrebuffer();
        }
      }

      _mark(
        'tick',
        positionMs: position.inMilliseconds,
        bufferedMs: buffered.inMilliseconds,
      );
      final advanced = position != _position;
      if (advanced) _everPlayed = true;
      if (advanced && !_seekMoveMarked) {
        _seekMoveMarked = true;
        _mark('positionMoved', positionMs: position.inMilliseconds);
      }
      _recordStall(advanced);
      if (_inStall && kickLive && buffered < const Duration(seconds: 1)) {
        _thinStallAt = DateTime.now();
      }
      final warningChanged = _delivery.update(
        DateTime.now(),
        active:
            kickLive &&
            _everPlayed &&
            !_connectionLost &&
            _wantsToPlay(position),
        struggling:
            buffered < const Duration(seconds: 1) && _inStall ||
            _thinStallAt != null &&
                DateTime.now().difference(_thinStallAt!) <
                    const Duration(seconds: 5) &&
                _stallStarts.length >= 2,
      );
      // Before the early return below: a dead connection is precisely a tick
      // where nothing changed.
      _watchConnection(
        position: position,
        progressed:
            advanced ||
            (_isLive
                ? infoChanged
                : buffered != _buffered ||
                      !listEquals(ranges, _bufferedRanges)),
      );
      // infoChanged covers the stalled-broadcast case: the position stops
      // moving while the live edge keeps advancing, which is precisely what
      // the jump below exists to catch.
      if (!warningChanged &&
          !advanced &&
          !infoChanged &&
          buffered == _buffered &&
          listEquals(ranges, _bufferedRanges)) {
        return;
      }
      if (advanced &&
          (_phase == PlaybackPhase.buffering ||
              _phase == PlaybackPhase.ended)) {
        // Frames are flowing. Trust that over waiting for a status event that
        // may never come — and over one that already came and was wrong: a
        // video reporting `end` while its position advances has not ended.
        _syncPhaseWithPlayerState();
      }
      if (_isLive && advanced) _wallBase ??= position;
      _position = position;
      _buffered = buffered;
      _bufferedRanges = ranges;
      // A broadcast that has lost ground is put back at the edge rather than
      // left to play out an ever-growing delay.
      if (_isLive && !kickLive && liveLag > maxLiveLag) _jumpToLive();
      if (_isLive) _catchUp();
      notifyListeners();
    });
  }

  /// Flags a stream that should be playing but has neither moved nor received
  /// anything for [_connectionTimeout]. "Received" is the buffer for a video
  /// and the live edge for a broadcast, so slow-but-alive never trips it.
  void _watchConnection({
    required Duration position,
    required bool progressed,
  }) {
    if (_connectionLost ||
        _watchdogOff ||
        progressed ||
        !_wantsToPlay(position)) {
      _starvedSince = null;
      return;
    }
    final now = DateTime.now();
    final since = _starvedSince ??= now;
    if (now.difference(since) < _connectionTimeout) return;
    _connectionLost = true;
    _event(PlaybackEvent.connectionLost);
    notifyListeners();
  }

  bool _wantsToPlay(Duration position) => switch (_phase) {
    PlaybackPhase.opening ||
    PlaybackPhase.buffering ||
    PlaybackPhase.playing => true,
    // A dropped connection often reads as the end: FFmpeg gives up and libmdk
    // stops. A broadcast never ends on its own terms here — if it really has,
    // re-resolving says so — and a video that stops short of its length has
    // not finished.
    PlaybackPhase.ended =>
      _isLive ||
          (_duration > Duration.zero && position < _duration - _endSlack),
    // The pre-roll hold pauses libmdk while waiting on data.
    PlaybackPhase.paused => _resumeAfterPrebuffer,
    PlaybackPhase.idle || PlaybackPhase.failed => false,
  };

  /// True once nothing [_readMediaInfo] fetches can still change.
  bool get _mediaInfoSettled =>
      _duration > Duration.zero && _aspectRatio != null;

  /// Pulls length, live edge and frame shape out of libmdk in one go, and
  /// reports whether any of them moved.
  ///
  /// Deliberately the only reader of `mediaInfo` on the hot path. Each access
  /// makes fvp rebuild the entire graph across the FFI boundary — a
  /// `MediaInfo`, a metadata map filled one entry per native call, and a
  /// `StreamInfo` plus codec-parameter struct per stream. It used to run
  /// twice per tick per tab: once here and once from the `aspectRatio` getter
  /// inside a build method.
  bool _readMediaInfo() {
    final info = _player.mediaInfo;
    var changed = false;

    final reported = Duration(milliseconds: info.duration);
    if (_isLive) {
      // On a broadcast this field is how much has been read, not a length.
      if (reported != _liveEdge) {
        _liveEdge = reported;
        changed = true;
      }
    } else if (reported > Duration.zero && reported != _duration) {
      _duration = reported;
      changed = true;
    }

    final codec = info.video?.firstOrNull?.codec;
    if (codec != null && codec.width > 0 && codec.height > 0) {
      // A pixel aspect ratio of zero would make the display ratio infinite
      // and then zero, which AspectRatio asserts on. Square pixels are the
      // right assumption when the container declines to say.
      final par = codec.par > 0 ? codec.par : 1.0;
      final ratio = codec.width / (codec.height / par);
      if (ratio != _aspectRatio) {
        _aspectRatio = ratio;
        changed = true;
      }
    }

    return changed;
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _onStateChanged(
    ({mdk.PlaybackState oldValue, mdk.PlaybackState newValue}) change,
  ) {
    if (_video == null) return;
    switch (change.newValue) {
      // libmdk exposes Running and Playing as separate names for the same
      // "not paused, not stopped" state.
      case mdk.PlaybackState.playing:
      case mdk.PlaybackState.running:
        _setPhase(PlaybackPhase.playing);
      case mdk.PlaybackState.paused:
        _setPhase(PlaybackPhase.paused);
      case mdk.PlaybackState.stopped:
      case mdk.PlaybackState.notRunning:
        // open() stops the previous media before loading the next one; that
        // teardown is not the end of anything the viewer is watching.
        if (_phase != PlaybackPhase.failed && _phase != PlaybackPhase.opening) {
          _setPhase(PlaybackPhase.ended);
        }
    }
  }

  void _onMediaStatus(
    ({mdk.MediaStatus oldValue, mdk.MediaStatus newValue}) change,
  ) {
    final status = change.newValue;
    _mark('status:0x${status.rawValue.toRadixString(16)}');
    if (status.test(mdk.MediaStatus.invalid)) {
      // Mid-stream, this is the network or an expired link: reconnect rather
      // than leave the viewer an error to act on.
      if (_everPlayed && !_connectionLost) {
        _connectionLost = true;
        _event(PlaybackEvent.connectionLost);
      }
      _fail(
        'That stream could not be opened. The link may have expired — try '
        'loading the video again.',
      );
      return;
    }
    if (_phase == PlaybackPhase.failed) return;

    if (status.test(mdk.MediaStatus.end)) {
      // Phase only. Stopping the ticker here froze the position, the clock
      // and the scrubber for good: `end` is one flag in a bitmask and HLS
      // raises it transiently — at a discontinuity, or on a short segment —
      // and nothing outside `open()` ever started the ticker again. Quality,
      // volume and fullscreen kept working because none of them read the
      // position, which is what made it look like half the bar had frozen.
      // A ticker with nothing to report costs an early return.
      _setPhase(PlaybackPhase.ended);
      return;
    }
    if (status.test(mdk.MediaStatus.buffering) ||
        status.test(mdk.MediaStatus.stalled)) {
      _setPhase(PlaybackPhase.buffering);
      return;
    }
    // Buffering has cleared. libmdk does not change PlaybackState across a
    // seek, so no state-change event will arrive to take us out of
    // [PlaybackPhase.buffering] — without this the spinner stays up and the
    // transport button keeps showing "play" while the video is running.
    _syncPhaseWithPlayerState();
  }

  void _syncPhaseWithPlayerState() {
    switch (_player.state) {
      case mdk.PlaybackState.playing:
      case mdk.PlaybackState.running:
        _setPhase(PlaybackPhase.playing);
      case mdk.PlaybackState.paused:
        _setPhase(PlaybackPhase.paused);
      case mdk.PlaybackState.stopped:
      case mdk.PlaybackState.notRunning:
        break;
    }
  }

  void _onEvent(mdk.MediaEvent event) {
    if (event.category != 'reader.buffering') {
      _mark('event:${event.category}:${event.detail}');
    }
    // libmdk announces the decoder it settled on as it opens it — the only
    // way to tell hardware decoding from a silent software fallback.
    if (event.category == 'decoder.video' && event.detail.isNotEmpty) {
      _decoder = event.detail;
      notifyListeners();
    }
  }

  void _fail(String message) {
    if (_phase != PlaybackPhase.failed) {
      _event(
        (textureId.value ?? -1) < 0
            ? PlaybackEvent.openFailed
            : PlaybackEvent.playbackFailed,
      );
    }
    _errorMessage = message;
    _stopTicker();
    _setPhase(PlaybackPhase.failed);
  }

  void _setPhase(PlaybackPhase phase) {
    // Holding for a pre-roll is a pause as far as libmdk is concerned, but
    // the viewer is waiting on data rather than on themselves — so it reads
    // as buffering, spinner and all, not as a paused video.
    if (_resumeAfterPrebuffer && phase == PlaybackPhase.paused) {
      phase = PlaybackPhase.buffering;
    }
    if (_phase == phase) return;
    _mark('phase:${phase.name}');
    if (_catchingUp &&
        _phase == PlaybackPhase.playing &&
        phase == PlaybackPhase.buffering) {
      _target = liveLag + _catchUpStallMargin > _target
          ? liveLag + _catchUpStallMargin
          : _target;
      _resetCatchUp();
    }
    if (phase == PlaybackPhase.buffering) {
      _buffering = Stopwatch()..start();
      _event(PlaybackEvent.bufferingStarted);
    } else {
      _finishBuffering(resumed: phase == PlaybackPhase.playing);
    }
    _phase = phase;
    _syncScreenWake();
    notifyListeners();
  }

  void _finishBuffering({bool resumed = false}) {
    final timer = _buffering;
    if (timer == null) return;
    _buffering = null;
    _event(
      PlaybackEvent.bufferingEnded,
      elapsedMs: timer.elapsedMilliseconds,
      resumed: resumed,
    );
  }

  /// Awake while the viewer is waiting on or watching a stream; a paused,
  /// ended or failed one lets the OS idle as usual.
  void _syncScreenWake() {
    final awake =
        _phase == PlaybackPhase.opening ||
        _phase == PlaybackPhase.buffering ||
        _phase == PlaybackPhase.playing;
    awake
        ? ScreenWake.instance.acquire(this)
        : ScreenWake.instance.release(this);
  }

  @override
  void dispose() {
    _finishBuffering();
    _disposed = true;
    ScreenWake.instance.release(this);
    _stopTicker();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _discard(_player);
    _sharedCacheBudget.update(_updateCacheShare, holdsVideo: false);
    super.dispose();
  }
}
