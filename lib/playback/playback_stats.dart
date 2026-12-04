import '../domain/models/cache_limit.dart';
import '../domain/models/delivery_stats.dart';
import '../domain/models/media_track.dart';

/// One region of a video libmdk currently holds, as a span of its timeline.
///
/// A record rather than a class: these are compared by value every tick to
/// decide whether the scrubber needs repainting, and records give that for
/// free.
typedef CachedRange = ({Duration start, Duration end});

/// A snapshot of what the player is actually doing, for the stats overlay.
///
/// Everything here is read from libmdk or from the format yt-dlp resolved —
/// nothing is estimated. Fields that this stack cannot report are absent
/// rather than zero: libmdk's Dart API exposes no dropped-frame counter, so
/// there is no dropped-frame line (stalls are measured from the position
/// instead), and inventing one would be worse than leaving the panel shorter
/// than YouTube's.
final class PlaybackStats {
  const PlaybackStats({
    required this.videoId,
    required this.isLive,
    this.isLowLatency = false,
    this.track,
    this.audio,
    this.decoder,
    this.stalledTotal = Duration.zero,
    this.stalledRecent = Duration.zero,
    this.stallCount = 0,
    this.autoLiveSeeks = 0,
    this.kickLive = false,
    this.stallCountRecent = 0,
    this.stallWindow = Duration.zero,
    this.decodedWidth,
    this.decodedHeight,
    this.decodedFrameRate,
    this.pixelFormat,
    this.container,
    this.measuredBitrateKbps,
    this.audioChannels,
    this.audioSampleRate,
    this.playbackRate = 1,
    this.cachedRanges = const [],
    this.buffered = Duration.zero,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.liveLag = Duration.zero,
    this.wallClockLatency,
    this.rewound,
    this.delivery,
    this.volume = 1,
    this.cacheLimit = const CacheLimit(),
    this.readAheadLimit,
  });

  final String videoId;
  final bool isLive;

  /// Reading segments still being encoded; see `LowLatencyHlsProxy`.
  final bool isLowLatency;

  /// The formats yt-dlp picked. Their `formatId` is the itag, which is what
  /// YouTube's own panel shows in brackets after each codec.
  final VideoTrack? track;
  final AudioTrack? audio;

  /// What libmdk opened, e.g. `MFT`, `D3D11`, `VAAPI`, `FFmpeg`, `dav1d`.
  final String? decoder;

  /// Time playback stood still while it should have been moving, since the
  /// video opened and within the last [stallWindow]. Not dropped frames:
  /// libmdk reports none, so this is measured from the position instead.
  final Duration stalledTotal;
  final Duration stalledRecent;

  /// How many separate stalls those durations are made of, in total and within
  /// [stallWindow]. A count says nothing about the cause: a slow network and a
  /// decoder that cannot keep up both read as the position standing still.
  final int autoLiveSeeks;
  final bool kickLive;
  final int stallCount;
  final int stallCountRecent;
  final Duration stallWindow;

  /// The frame size and rate libmdk is actually decoding, which is not
  /// necessarily what the format list advertised.
  final int? decodedWidth;
  final int? decodedHeight;
  final double? decodedFrameRate;
  final String? pixelFormat;

  /// Container as the demuxer names it, e.g. `hls,applehttp` or `mov,mp4`.
  final String? container;

  /// libmdk updates this to the realtime value while playing, so it is what
  /// the stream is costing now rather than what the format list claimed.
  final int? measuredBitrateKbps;

  final int? audioChannels;
  final int? audioSampleRate;

  /// Playback speed, 1 being normal.
  final double playbackRate;

  /// Every region libmdk is holding, which after a few seeks is more than
  /// one. Empty means the packet cache reported nothing — which is itself
  /// worth showing, since it says the cache is not doing its job.
  final List<CachedRange> cachedRanges;

  final Duration buffered;
  final Duration position;
  final Duration duration;
  final Duration liveLag;

  /// Ingest-to-screen delay from the segments' program date times; null when
  /// the stream carries none or the playlist has not been seen yet.
  final Duration? wallClockLatency;

  /// How far back a broadcast was rewound; null at the live edge.
  final Duration? rewound;

  /// What the loopback proxy measured, for streams that go through it; null
  /// for the ones that do not.
  final DeliveryStats? delivery;
  final double volume;

  final CacheLimit cacheLimit;

  /// The duration passed to the player, or null when it is unbounded.
  final Duration? readAheadLimit;

  /// Whether [decoder] names a hardware decoder rather than a software one.
  ///
  /// The software names are the fixed pair libmdk falls back to; anything
  /// else in `FvpPlayer._videoDecoders` is a hardware path.
  bool? get isHardwareDecoded => switch (decoder) {
    null => null,
    final name => !(name.startsWith('FFmpeg') || name.startsWith('dav1d')),
  };

  /// How much of the video is held across all [cachedRanges].
  Duration get cachedTotal => cachedRanges.fold(
    Duration.zero,
    (total, range) => total + (range.end - range.start),
  );

  /// `3840x2160@60`, from what is being decoded rather than what was offered.
  String? get decodedLabel {
    if (decodedWidth == null || decodedHeight == null) return null;
    final rate = decodedFrameRate;
    final suffix = rate == null || rate <= 0 ? '' : '@${rate.round()}';
    return '${decodedWidth}x$decodedHeight$suffix';
  }
}
