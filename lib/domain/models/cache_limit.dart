import 'dart:math' as math;

import 'media_track.dart';

/// Per-tab read-ahead for recorded video. Live streams ignore it.
final class CacheLimit {
  const CacheLimit.time(Duration this.window) : megabytes = null;
  const CacheLimit.size(int this.megabytes) : window = null;
  const CacheLimit.unlimited() : window = null, megabytes = null;

  final Duration? window;
  final int? megabytes;

  static const defaultLimit = CacheLimit.time(Duration(seconds: 30));
  static const offered = [
    defaultLimit,
    CacheLimit.time(Duration(minutes: 1)),
    CacheLimit.time(Duration(minutes: 2)),
    CacheLimit.time(Duration(minutes: 5)),
    CacheLimit.time(Duration(minutes: 10)),
    CacheLimit.size(50),
    CacheLimit.size(100),
    CacheLimit.size(250),
    CacheLimit.size(500),
    CacheLimit.unlimited(),
  ];

  String get label => switch ((window, megabytes)) {
    (_, final mb?) => '$mb MB (estimated)',
    (final d?, _) when d.inSeconds % 60 != 0 => '${d.inSeconds} seconds',
    (final d?, _) when d.inMinutes == 1 => '1 minute',
    (final d?, _) => '${d.inMinutes} minutes',
    _ => 'Unlimited',
  };

  /// Null is unbounded. Time presets retain their historical forward half.
  Duration? readAhead(VideoTrack? video, AudioTrack? audio) {
    final mb = megabytes;
    if (mb == null) return window == null ? null : window! ~/ 2;
    final videoKbps = _usableRate(video?.bitrateKbps);
    // shortcut: use the default time without a video bitrate, until libmdk
    // exposes a byte limit. Budget for separate audio even when it lacks a rate.
    if (videoKbps == null) return defaultLimit.readAhead(null, null);
    final audioKbps = audio == null ? 0 : _usableRate(audio.bitrateKbps) ?? 512;
    return Duration(
      milliseconds: math.max(
        1,
        (mb * 8000000 / (videoKbps + audioKbps)).floor(),
      ),
    );
  }

  static double? _usableRate(double? kbps) =>
      kbps != null && kbps.isFinite && kbps >= 1 ? kbps : null;

  @override
  bool operator ==(Object other) =>
      other is CacheLimit &&
      window == other.window &&
      megabytes == other.megabytes;

  @override
  int get hashCode => Object.hash(window, megabytes);
}
