import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../config/watch_history.dart';
import '../../../domain/models/media_ref.dart';
import '../../../domain/models/media_track.dart';
import '../../../domain/models/resolved_video.dart';
import '../../../playback/fvp_player.dart';
import '../../../playback/playback_stats.dart';

/// An immutable snapshot of what the player is doing.
///
/// [FvpPlayer] wraps native, mutable state and can only be a listenable; this
/// mirrors it into a value so the UI watches Riverpod state rather than a
/// ChangeNotifier, and so equality can skip rebuilds that change nothing.
final class PlaybackState {
  const PlaybackState({
    required this.phase,
    required this.generation,
    this.video,
    this.track,
    this.audio,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.cachedRanges = const [],
    this.playbackRate = 1,
    this.aspectRatio = 16 / 9,
    this.isLive = false,
    this.catchingUp = false,
    this.rewound,
    this.deliveryWarning = false,
    this.volume = 1,
    this.decoder,
    this.errorMessage,
    this.connectionLost = false,
    this.reconnectReason,
  });

  factory PlaybackState.of(FvpPlayer player) => PlaybackState(
    phase: player.phase,
    generation: player.openGeneration,
    video: player.video,
    track: player.track,
    audio: player.audio,
    position: player.position,
    duration: player.duration,
    buffered: player.buffered,
    cachedRanges: player.bufferedRanges,
    playbackRate: player.playbackRate,
    aspectRatio: player.aspectRatio,
    isLive: player.isLive,
    catchingUp: player.catchingUp,
    rewound: player.rewound,
    deliveryWarning: player.deliveryWarning,
    volume: player.volume,
    decoder: player.decoder,
    errorMessage: player.errorMessage,
    connectionLost: player.connectionLost,
    reconnectReason: player.reconnectReason,
  );

  final PlaybackPhase phase;

  /// Bumped whenever the player is reopened. Included in equality so a player
  /// swap always counts as a change and the video surface rebinds to the new
  /// texture notifier.
  final int generation;
  final ResolvedVideo? video;
  final VideoTrack? track;
  final AudioTrack? audio;
  final Duration position;
  final Duration duration;

  /// How much is buffered ahead of [position]. Zero while live.
  final Duration buffered;

  /// Every region libmdk holds, which after seeking about is more than one.
  final List<CachedRange> cachedRanges;

  /// Playback speed, 1 being normal. Always 1 on a live stream.
  final double playbackRate;

  /// Shape of the open stream, 16:9 until libmdk has parsed it. Carried in
  /// the snapshot rather than read off the player, so the surface rebuilds
  /// when it changes instead of having to poll for it.
  final double aspectRatio;

  /// A broadcast in progress: no scrubber, no elapsed time, no end.
  final bool isLive;

  /// A Kick broadcast is being sped up to reach the latency target.
  final bool catchingUp;

  /// A Kick broadcast was moved back by this much; null at the live edge.
  final Duration? rewound;
  final bool deliveryWarning;
  final double volume;

  /// The decoder libmdk actually opened, e.g. `MFT`, `VAAPI`, `FFmpeg`.
  final String? decoder;
  final String? errorMessage;

  /// The stream dropped and is being reconnected; see
  /// [FvpPlayer.connectionLost].
  final bool connectionLost;
  final String? reconnectReason;

  bool get isPlaying => phase == PlaybackPhase.playing;
  bool get isBusy =>
      phase == PlaybackPhase.opening || phase == PlaybackPhase.buffering;
  bool get hasVideo => video != null && phase != PlaybackPhase.failed;

  /// Where the buffer reaches on the timeline, capped at [duration] so it
  /// cannot overshoot the scrubber it is drawn on. Null when there is nothing
  /// to draw it against — a live stream, or a video still opening.
  Duration? get bufferedTo {
    if (isLive || duration <= Duration.zero) return null;
    final end = position + buffered;
    return end > duration ? duration : end;
  }

  /// Selectable qualities for the open video, best first.
  List<VideoTrack> get qualities => video?.videoTracks ?? const [];

  /// Selectable audio languages, original first. Empty or single-entry when
  /// the video was published without dubs.
  List<AudioTrack> get audioTracks => video?.audioTracks ?? const [];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackState &&
          phase == other.phase &&
          generation == other.generation &&
          identical(video, other.video) &&
          identical(track, other.track) &&
          identical(audio, other.audio) &&
          position == other.position &&
          duration == other.duration &&
          buffered == other.buffered &&
          listEquals(cachedRanges, other.cachedRanges) &&
          playbackRate == other.playbackRate &&
          aspectRatio == other.aspectRatio &&
          isLive == other.isLive &&
          catchingUp == other.catchingUp &&
          rewound == other.rewound &&
          deliveryWarning == other.deliveryWarning &&
          volume == other.volume &&
          decoder == other.decoder &&
          errorMessage == other.errorMessage &&
          connectionLost == other.connectionLost &&
          reconnectReason == other.reconnectReason;

  @override
  int get hashCode => Object.hash(
    phase,
    generation,
    video,
    track,
    audio,
    position,
    duration,
    buffered,
    Object.hashAll(cachedRanges),
    playbackRate,
    aspectRatio,
    isLive,
    catchingUp,
    rewound,
    deliveryWarning,
    volume,
    decoder,
    errorMessage,
    connectionLost,
    reconnectReason,
  );
}

/// Publishes [PlaybackState] and forwards transport commands to the player.
final class PlaybackController extends Notifier<PlaybackState> {
  /// Riverpod hands a family notifier its argument through the constructor.
  PlaybackController(this.tabId);

  final int tabId;

  @override
  PlaybackState build() {
    final player = ref.watch(fvpPlayerProvider(tabId));
    player.startBuffer = ref.watch(
      preferencesProvider.select((preferences) => preferences.startBuffer),
    );
    player.latencyTarget = ref.watch(
      preferencesProvider.select(
        (preferences) => preferences.kickLatencyTarget,
      ),
    );
    player.hardwareDecoding = ref.watch(
      preferencesProvider.select((preferences) => preferences.hardwareDecoding),
    );
    void sync() {
      state = PlaybackState.of(player);
      _rememberProgress(state);
    }

    player.addListener(sync);
    ref.onDispose(() => player.removeListener(sync));
    return PlaybackState.of(player);
  }

  FvpPlayer get _player => ref.read(fvpPlayerProvider(tabId));

  /// Feeds the cards' watched bar. Only YouTube recordings: a broadcast has no
  /// end to be partway to, and Kick has no cards that show it.
  void _rememberProgress(PlaybackState s) {
    final video = s.video;
    if (video == null ||
        video.isLive ||
        video.site != MediaSite.youtube ||
        video.kind != MediaKind.video) {
      return;
    }
    ref
        .read(watchHistoryProvider.notifier)
        .record(
          video.id,
          s.position,
          s.duration,
          force:
              s.phase == PlaybackPhase.paused || s.phase == PlaybackPhase.ended,
        );
  }

  Future<void> open(
    ResolvedVideo video, {
    VideoTrack? track,
    AudioTrack? audio,
    Duration resumeAt = Duration.zero,
  }) => _player.open(video, track: track, audio: audio, resumeAt: resumeAt);

  void setReconnectReason(String? reason) => _player.reconnectReason = reason;

  void abandonReconnect() => _player.abandonReconnect();

  Future<void> selectTrack(VideoTrack track) => _player.selectTrack(track);

  Future<void> selectAudio(AudioTrack audio) => _player.selectAudio(audio);

  void goLive() => _player.goLive();

  Future<bool> rewind(Duration back) => _player.rewind(back);

  void togglePlayPause() => _player.togglePlayPause();

  Future<void> seek(Duration position) => _player.seek(position);

  /// Moves by [delta] from the current position, clamped by the player.
  Future<void> skip(Duration delta) => _player.hasVideo
      ? _player.seek(_player.position + delta)
      : Future.value();

  void setVolume(double value) => _player.volume = value;

  /// What unmuting goes back to. Only a mute records it: a slider dragged
  /// down to silence passes through near-zero values nobody chose.
  double _unmutedVolume = 1;

  void toggleMute() {
    final volume = _player.volume;
    if (volume > 0) {
      _unmutedVolume = volume;
      _player.volume = 0;
    } else {
      _player.volume = _unmutedVolume;
    }
  }

  void setPlaybackRate(double value) => _player.playbackRate = value;

  /// Steps to the next or previous offered speed, for the keyboard.
  void nudgePlaybackRate(int steps) {
    const rates = FvpPlayer.playbackRates;
    final at = rates.indexOf(_player.playbackRate);
    // An unlisted rate cannot be stepped from, so fall back to normal.
    final from = at < 0 ? rates.indexOf(1.0) : at;
    _player.playbackRate = rates[(from + steps).clamp(0, rates.length - 1)];
  }

  /// Read on demand by the stats overlay; see [FvpPlayer.stats].
  PlaybackStats? stats() => _player.stats();
}

final playbackProvider =
    NotifierProvider.family<PlaybackController, PlaybackState, int>(
      PlaybackController.new,
    );
