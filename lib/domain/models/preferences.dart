import 'kick_follow.dart';

/// Marks a [Preferences.copyWith] argument as "leave this one alone".
///
/// Five of these fields are meaningfully nullable — null means no quality
/// cap, the original audio language, anonymous requests, an unlimited cache —
/// so a plain `Type?` parameter cannot tell "not passed" from "set to null".
const Object _keep = Object();

/// User preferences that apply across tabs.
final class Preferences {
  const Preferences({
    this.maxHeight,
    this.defaultVolume = 1,
    this.audioLanguage,
    this.cookieSource,
    this.cookieFile,
    this.cacheWindow = defaultCacheWindow,
    this.startBuffer = defaultStartBuffer,
    this.kickLatencyTarget = defaultKickLatencyTarget,
    this.kickLowLatency = true,
    this.hardwareDecoding = true,
    this.kickMaxMbps,
    this.kickFollows = const [],
    this.kickTrackerStats = true,
  });

  /// Tallest stream to auto-select when a video opens, or null for the best
  /// available. YouTube's top tiers are large — the 4K VP9 stream of a typical
  /// video runs around 17 Mbps — so capping is as much about bandwidth as it
  /// is about decode cost.
  final int? maxHeight;

  /// Volume a newly opened tab starts at, 0–1.
  final double defaultVolume;

  /// BCP-47 tag of the audio language to prefer, or null for whatever the
  /// video was published in. YouTube's dubs are not obviously dubs until you
  /// hear them, so the original is the default.
  final String? audioLanguage;

  /// Where yt-dlp gets YouTube cookies, or null to stay anonymous. Signing in
  /// is what unlocks member-only formats such as 1080p Premium.
  ///
  /// One of [managedBrowser] or [cookieFileSource] — not a yt-dlp browser
  /// name. Both are translated into command-line arguments before yt-dlp sees
  /// them.
  final String? cookieSource;

  /// Path to a Netscape-format cookies.txt, used when [cookieSource] is
  /// [cookieFileSource].
  final String? cookieFile;

  /// How much of a video to keep cached, centred on the playhead, or null for
  /// as much as it takes.
  ///
  /// Half is read ahead of the picture and half is what has already played
  /// and is kept, so seeking either way lands in data already held instead of
  /// refetching it. Only the forward half is an exact bound; behind the
  /// playhead libmdk retains previously fetched ranges and evicts them
  /// least-recently-used, so that side is a target rather than a guarantee.
  ///
  /// It is held in memory, not on disk, so it costs roughly this many seconds
  /// times the stream's bitrate — a minute of 4K VP9 at 28 Mbps is about 210
  /// MB, and tabs cache in parallel. Null is that arithmetic with no ceiling,
  /// which is why it is offered rather than the default.
  ///
  /// Live streams ignore this entirely. A broadcast is kept at the live edge
  /// instead; see `FvpPlayer.maxLiveLag`.
  final Duration? cacheWindow;

  /// Fifteen seconds each way — the same memory the read-ahead alone used to
  /// take, so turning caching on does not quietly double anyone's footprint.
  static const defaultCacheWindow = Duration(seconds: 30);

  /// How much to hold before the picture starts.
  ///
  /// libmdk will not decode until it has this much buffered, so on a fresh
  /// video it is a pause before playback begins. It is not only that: the
  /// same threshold applies if playback later runs dry, so a larger value
  /// also means recovering from a stall with more in hand rather than
  /// stuttering straight back in.
  ///
  /// Ignored for live streams, which are kept at the edge and would only be
  /// pushed further behind by waiting.
  final Duration startBuffer;

  /// Applies live, to tabs already playing a Kick broadcast.
  final Duration kickLatencyTarget;

  /// Hard ceiling on Kick's download rate in Mbps, or null for none. Kick
  /// sends 2-second segments that arrive in bursts far above the stream's own
  /// bitrate (about 8.4 Mbps nominal); with a cap, segments are paced through
  /// the local proxy. Set it below the stream's bitrate and the picture will
  /// stall — that is what a hard cap means.
  final int? kickMaxMbps;

  static const offeredKickMaxMbps = <int?>[null, 10, 12, 15, 20, 30];

  static String kickMaxMbpsLabel(int? value) =>
      value == null ? 'Unlimited' : '$value Mbps';

  /// Play Kick broadcasts a few seconds behind the streamer instead of ten or
  /// more, by reading the segments still being encoded. On by default, since
  /// that is how Kick's own player behaves; the price is less in hand when
  /// the connection hiccups.
  final bool kickLowLatency;

  /// Ask libmdk for the platform's hardware decoders first. Off leaves only
  /// software decoding — slower and hotter, but the way out when a GPU driver
  /// draws garbage or refuses a stream.
  final bool hardwareDecoding;

  /// Followed Kick channels.
  final List<KickFollow> kickFollows;

  /// Draw KickTracker's stats under a Kick channel. Off, the section is not
  /// built and KickTracker is never asked.
  final bool kickTrackerStats;

  /// Enough to be a real head start without the wait being noticeable.
  /// libmdk's own default is one second.
  static const defaultStartBuffer = Duration(seconds: 2);

  /// How far behind its own newest data a Kick broadcast is sped up to sit;
  /// see `FvpPlayer.latencyTarget`. Matches the web player's default.
  static const defaultKickLatencyTarget = Duration(seconds: 1);
  static const offeredKickLatencyTargets = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ];

  /// Offered in settings. Zero means start decoding the moment anything
  /// arrives, which is the fastest start and the most fragile.
  static const offeredStartBuffer = [
    Duration.zero,
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ];

  static String startBufferLabel(Duration value) => switch (value) {
    Duration.zero => 'None',
    final d when d.inMilliseconds < 1000 =>
      '${(d.inMilliseconds / 1000).toStringAsFixed(1)} seconds',
    final d when d.inSeconds == 1 => '1 second',
    final d => '${d.inSeconds} seconds',
  };

  /// The cache sizes offered in settings. Past a couple of minutes the memory
  /// is real on a high-bitrate stream, and null has no ceiling at all.
  static const offeredCacheWindow = <Duration?>[
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 10),
    null,
  ];

  static String cacheWindowLabel(Duration? value) => switch (value) {
    null => 'Unlimited',
    final d when d.inSeconds < 60 => '${d.inSeconds} seconds',
    final d when d.inMinutes == 1 => '1 minute',
    final d => '${d.inMinutes} minutes',
  };

  /// The browser Viewmux downloads and manages itself.
  static const managedBrowser = 'viewmux-browser';

  /// A cookies.txt the viewer exported themselves.
  static const cookieFileSource = 'cookie-file';

  /// Languages YouTube dubs into most often. Not exhaustive — a video may
  /// offer one that is not here, which the player's own audio menu can still
  /// select for that video.
  static const offeredLanguages = <String, String>{
    'en': 'English',
    'es': 'Spanish',
    'pt': 'Portuguese',
    'fr': 'French',
    'de': 'German',
    'it': 'Italian',
    'hi': 'Hindi',
    'ar': 'Arabic',
    'ja': 'Japanese',
    'ko': 'Korean',
    'ru': 'Russian',
    'id': 'Indonesian',
    'tr': 'Turkish',
    'vi': 'Vietnamese',
    'pl': 'Polish',
    'zh-Hans': 'Chinese (Simplified)',
  };

  /// Returns a copy with the named fields replaced.
  ///
  /// Exists so that adding a preference means touching this class alone.
  /// Every setter used to spell out all seven fields, and leaving one out of
  /// one setter silently reset it — a bug with no symptom until a user
  /// noticed a setting undoing itself.
  Preferences copyWith({
    Object? maxHeight = _keep,
    double? defaultVolume,
    Object? audioLanguage = _keep,
    Object? cookieSource = _keep,
    Object? cookieFile = _keep,
    Object? cacheWindow = _keep,
    Duration? startBuffer,
    Duration? kickLatencyTarget,
    bool? kickLowLatency,
    bool? hardwareDecoding,
    Object? kickMaxMbps = _keep,
    List<KickFollow>? kickFollows,
    bool? kickTrackerStats,
  }) => Preferences(
    maxHeight: identical(maxHeight, _keep) ? this.maxHeight : maxHeight as int?,
    defaultVolume: defaultVolume ?? this.defaultVolume,
    audioLanguage: identical(audioLanguage, _keep)
        ? this.audioLanguage
        : audioLanguage as String?,
    cookieSource: identical(cookieSource, _keep)
        ? this.cookieSource
        : cookieSource as String?,
    cookieFile: identical(cookieFile, _keep)
        ? this.cookieFile
        : cookieFile as String?,
    cacheWindow: identical(cacheWindow, _keep)
        ? this.cacheWindow
        : cacheWindow as Duration?,
    startBuffer: startBuffer ?? this.startBuffer,
    kickLatencyTarget: kickLatencyTarget ?? this.kickLatencyTarget,
    kickLowLatency: kickLowLatency ?? this.kickLowLatency,
    hardwareDecoding: hardwareDecoding ?? this.hardwareDecoding,
    kickMaxMbps: identical(kickMaxMbps, _keep)
        ? this.kickMaxMbps
        : kickMaxMbps as int?,
    kickFollows: kickFollows ?? this.kickFollows,
    kickTrackerStats: kickTrackerStats ?? this.kickTrackerStats,
  );

  String get audioLanguageLabel => switch (audioLanguage) {
    null => 'Original audio',
    final tag => offeredLanguages[tag] ?? tag,
  };

  /// The heights offered in settings, best first.
  static const offeredHeights = [2160, 1440, 1080, 720, 480, 360];

  String get maxHeightLabel =>
      maxHeight == null ? 'Best available' : '${maxHeight}p';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Preferences &&
          maxHeight == other.maxHeight &&
          defaultVolume == other.defaultVolume &&
          audioLanguage == other.audioLanguage &&
          cookieSource == other.cookieSource &&
          cookieFile == other.cookieFile &&
          cacheWindow == other.cacheWindow &&
          startBuffer == other.startBuffer &&
          kickLatencyTarget == other.kickLatencyTarget &&
          kickLowLatency == other.kickLowLatency &&
          hardwareDecoding == other.hardwareDecoding &&
          kickMaxMbps == other.kickMaxMbps &&
          _listEquals(kickFollows, other.kickFollows) &&
          kickTrackerStats == other.kickTrackerStats;

  @override
  int get hashCode => Object.hash(
    maxHeight,
    defaultVolume,
    audioLanguage,
    cookieSource,
    cookieFile,
    cacheWindow,
    startBuffer,
    kickLatencyTarget,
    kickLowLatency,
    hardwareDecoding,
    kickMaxMbps,
    Object.hashAll(kickFollows),
    kickTrackerStats,
  );
}

bool _listEquals<T>(List<T>? a, List<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
