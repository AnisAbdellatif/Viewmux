import 'dart:math' as math;

import 'media_track.dart';

/// Independent time and shared size limits for recorded video.
final class CacheLimit {
  const CacheLimit({this.window = defaultWindow, this.megabytes});

  // Stored as the historical window; the forward limit is half of it.
  static const defaultWindow = Duration(seconds: 30);
  static const offeredWindows = [
    defaultWindow,
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 10),
    null,
  ];
  static const offeredMegabytes = [50, 100, 250, 500, null];

  final Duration? window;
  final int? megabytes;

  static String timeLabel(Duration? window) => switch (window) {
    null => 'Unlimited',
    final d when d.inSeconds % 120 == 0 => '${d.inMinutes ~/ 2} minutes',
    final d => '${(d ~/ 2).inSeconds} seconds',
  };

  static String sizeLabel(int? mb) =>
      mb == null ? 'Unlimited' : '$mb MB (estimated)';

  /// Null is unbounded. Otherwise the tighter limit wins.
  Duration? readAhead(VideoTrack? video, AudioTrack? audio, {int tabs = 1}) {
    final time = window == null ? null : window! ~/ 2;
    final mb = megabytes;
    if (mb == null) return time;
    // shortcut: budget conservatively for missing rates until libmdk exposes
    // a byte limit. Muxed video already includes its audio bitrate.
    final videoKbps = _usableRate(video?.bitrateKbps) ?? 50000;
    final audioKbps = audio == null || video?.hasAudio == true
        ? 0
        : _usableRate(audio.bitrateKbps) ?? 512;
    final size = Duration(
      milliseconds: math.max(
        1,
        (mb * 8000000 / tabs / (videoKbps + audioKbps)).floor(),
      ),
    );
    return time != null && time < size ? time : size;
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
