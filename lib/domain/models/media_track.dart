/// One selectable video stream from YouTube's format list.
final class VideoTrack {
  const VideoTrack({
    required this.formatId,
    required this.url,
    this.codec,
    this.height,
    this.fps,
    this.bitrateKbps,
    this.hasAudio = false,
    this.isAdaptive = false,
    this.note,
  });

  final String formatId;
  final Uri url;
  final String? codec;
  final int? height;
  final int? fps;
  final double? bitrateKbps;

  /// True for a progressive format that already carries sound, in which case
  /// no separate audio stream should be attached.
  final bool hasAudio;

  /// yt-dlp's own description of the format, e.g. `1080p Premium`. The only
  /// place the Premium tier is named at all.
  final String? note;

  /// The higher-bitrate tier YouTube serves only to members. It is not a
  /// different resolution or codec, so nothing else distinguishes it.
  bool get isPremium => note?.toLowerCase().contains('premium') ?? false;

  /// Delivered as an HLS playlist rather than a single file. YouTube reserves
  /// its highest bitrates for these, so they are worth playing — but they are
  /// a different code path inside FFmpeg, and worth being able to identify
  /// when a stream misbehaves.
  final bool isAdaptive;

  /// The same stream fetched from somewhere else — the low-latency proxy's
  /// loopback URL for a Kick variant.
  VideoTrack withUrl(Uri url) => VideoTrack(
    formatId: formatId,
    url: url,
    codec: codec,
    height: height,
    fps: fps,
    bitrateKbps: bitrateKbps,
    hasAudio: hasAudio,
    isAdaptive: isAdaptive,
    note: note,
  );

  /// `2160p60`, the way a viewer thinks about quality.
  String get label {
    if (height == null) return formatId;
    final rate = fps != null && fps! > 30 ? '$fps' : '';
    return '${height}p$rate';
  }

  /// `VP9`, `AV1`, `H.264` — the family, not the full profile string.
  String get codecLabel => switch (codec) {
    final c? when c.startsWith('av01') => 'AV1',
    final c? when c.startsWith('vp9') || c.startsWith('vp09') => 'VP9',
    final c? when c.startsWith('avc1') || c.startsWith('h264') => 'H.264',
    final c? when c.startsWith('hev1') || c.startsWith('hvc1') => 'HEVC',
    final c? when c != 'none' => c.split('.').first,
    _ => 'unknown',
  };

  /// What the quality menu shows beside the resolution.
  String get detailLabel => [
    codecLabel,
    if (bitrateLabel.isNotEmpty) bitrateLabel,
    if (isAdaptive) 'HLS',
    if (isPremium) 'Premium',
  ].join('  ·  ');

  String get bitrateLabel => switch (bitrateKbps) {
    final b? when b >= 1000 => '${(b / 1000).toStringAsFixed(1)} Mbps',
    final b? => '${b.round()} kbps',
    _ => '',
  };

  /// Groups formats that are the same picture at a different bitrate, so the
  /// menu shows one entry per resolution/codec pair rather than a dozen.
  ///
  /// Premium forms its own group: it is the same resolution and codec as the
  /// free tier, so it would otherwise be collapsed away — and if the free HLS
  /// variant happened to carry the higher bitrate, the tier the viewer pays
  /// for would silently vanish from the menu.
  ///
  /// A demanding HLS format forms its own group too, for a reason that only
  /// shows up at the top of the ladder. The same 2160p60 VP9 exists as a 28
  /// Mbps playlist and a 17.2 Mbps file, and keeping only the higher bitrate
  /// hid the file entirely — leaving "drop to 1440p" as the only way out of a
  /// stream that stutters. The two are delivered quite differently: a
  /// playlist arrives at whatever the link gives (measured 34.4 Mbps here,
  /// just 1.23x what the 28 Mbps stream needs), while a plain file is
  /// throttled to about twice its own bitrate and so carries roughly 2x
  /// headroom by construction. The modest variant is often the one that
  /// actually plays.
  ///
  /// Only above [_deliveryMattersKbps], though. Below it every variant fits
  /// down any link that can play the video at all, and splitting them would
  /// add a dozen 240p rows nobody has a reason to choose between.
  String get groupKey =>
      '$height:$fps:$codecLabel:${isPremium ? 'premium' : 'standard'}'
      '${_deliveryMatters ? ':hls' : ''}';

  /// Roughly where a stream starts to be a meaningful fraction of an ordinary
  /// connection, and so where "which delivery path" stops being trivia.
  static const _deliveryMattersKbps = 5000;

  bool get _deliveryMatters =>
      isAdaptive && (bitrateKbps ?? 0) >= _deliveryMattersKbps;
}

/// The audio stream attached alongside a video-only [VideoTrack].
///
/// YouTube now ships dubbed audio as extra tracks on the same video, so a
/// popular upload can carry a hundred of these. Picking by bitrate alone lands
/// you in whichever language sorts first, which is how a viewer ends up
/// watching an English video in Vietnamese.
final class AudioTrack {
  const AudioTrack({
    required this.formatId,
    required this.url,
    this.codec,
    this.bitrateKbps,
    this.language,
    this.isOriginal = false,
    this.isAdaptive = false,
    this.note,
  });

  final String formatId;
  final Uri url;
  final String? codec;
  final double? bitrateKbps;

  /// Delivered as an HLS playlist rather than a single file; the bandwidth
  /// cap has to route the two differently.
  final bool isAdaptive;

  AudioTrack withUrl(Uri url) => AudioTrack(
    formatId: formatId,
    url: url,
    codec: codec,
    bitrateKbps: bitrateKbps,
    language: language,
    isOriginal: isOriginal,
    isAdaptive: isAdaptive,
    note: note,
  );

  /// BCP-47 tag as YouTube reports it, e.g. `en-US` or `es`. Null on a video
  /// that has only one audio track and therefore names no language.
  final String? language;

  /// The track the video was published with, rather than a dub. yt-dlp marks
  /// it with `language_preference: 10`.
  final bool isOriginal;

  /// yt-dlp's own description, e.g. `English (US) original (default), medium`.
  /// Used for the label so the names match what YouTube calls them.
  final String? note;

  String get codecLabel => switch (codec) {
    final c? when c.startsWith('mp4a') => 'AAC',
    final c? when c.startsWith('opus') => 'Opus',
    final c? when c != 'none' => c.split('.').first,
    _ => 'unknown',
  };

  /// `English (US) original (default)` — the human part of [note], with the
  /// trailing quality tier dropped.
  String get label {
    if (language == null) return 'Default';
    final described = note?.split(',').first.trim();
    return described != null && described.isNotEmpty ? described : language!;
  }

  /// Groups the same language at different bitrates into one entry.
  String get groupKey => language ?? '';

  /// True when this track is in [tag]'s language, tolerating the difference
  /// between `en` and `en-US`.
  bool matchesLanguage(String tag) {
    final own = language;
    if (own == null) return false;
    final a = own.toLowerCase();
    final b = tag.toLowerCase();
    return a == b || a.startsWith('$b-') || b.startsWith('$a-');
  }
}
