import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/feed_video.dart';
import '../../domain/models/subscribed_channel.dart';
import '../../domain/models/video_comment.dart';
import '../../domain/models/media_track.dart';
import '../../domain/models/resolved_video.dart';
import '../../domain/youtube_link.dart';
import 'youtube_session_service.dart';

/// Raised when yt-dlp itself is missing or cannot resolve a URL.
///
/// Carries a message meant for the user, not a stack trace: "yt-dlp isn't
/// installed" is something they can act on.
final class YtDlpException implements Exception {
  const YtDlpException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Resolves a YouTube page URL to playable stream URLs by shelling out to
/// yt-dlp.
final class YtDlpService {
  YtDlpService({String? executable, this.managedExecutable, this.session})
    : _configuredExecutable = executable;

  /// The copy `YtDlpUpdater` keeps in the user's data directory. Tried before
  /// the bundled one: it only exists once the viewer took an update, so it is
  /// at least as new as what shipped (shortcut: not compared with the bundled
  /// version, an app update that bundles newer is shadowed until the next
  /// in-app update).
  final String? managedExecutable;

  /// The viewer's YouTube sign-in, or null to stay anonymous. Only the calls
  /// that need an account use it; see [_runSignedIn].
  final YoutubeSessionService? session;

  /// Overrides discovery, e.g. `--dart-define=YTDLP_PATH=/opt/bin/yt-dlp`.
  static const _definedPath = String.fromEnvironment('YTDLP_PATH');

  /// How long a single yt-dlp run may take before it is killed.
  static const _deadline = Duration(seconds: 60);

  /// [_run] with the sign-in lent to it, when there is one.
  Future<ProcessResult> _runSignedIn(String binary, List<String> arguments) {
    final jar = session;
    if (jar == null) return _run(binary, arguments);
    return jar.withJar((cookies) => _run(binary, [...arguments, ...cookies]));
  }

  /// [Process.run] with a deadline. yt-dlp can hang — a locked cookie
  /// database, a stalled connection — and the loader waits on it with its
  /// submit button disabled, so a hang would otherwise lock the tab for good.
  static Future<ProcessResult> _run(
    String binary,
    List<String> arguments,
  ) async {
    final process = await Process.start(binary, arguments);
    final stdout = process.stdout.transform(systemEncoding.decoder).join();
    final stderr = process.stderr.transform(systemEncoding.decoder).join();
    try {
      final exitCode = await process.exitCode.timeout(_deadline);
      return ProcessResult(process.pid, exitCode, await stdout, await stderr);
    } on TimeoutException {
      process.kill();
      throw const YtDlpException('yt-dlp did not finish within a minute.');
    }
  }

  final String? _configuredExecutable;
  String? _cachedExecutable;

  /// The yt-dlp binary this service will run, or null if none was found.
  String? get executable => _cachedExecutable ??= _discover();

  bool get isAvailable => executable != null;

  String? _discover() {
    final candidates = [
      ?_configuredExecutable,
      if (_definedPath.isNotEmpty) _definedPath,
      ?managedExecutable,
      // Beside the app, where a distributed build should carry it.
      if (Platform.isWindows)
        '${File(Platform.resolvedExecutable).parent.path}\\yt-dlp.exe'
      else
        '${File(Platform.resolvedExecutable).parent.path}/yt-dlp',
    ];
    for (final candidate in candidates) {
      if (_isUsable(candidate)) return File(candidate).absolute.path;
    }
    // Last resort. Whatever is on PATH is out of our hands and may be far
    // behind — Ubuntu's package was five months stale and returned no HLS
    // formats at all — so the checked-in copies above are preferred.
    final probe = Platform.isWindows ? 'where' : 'which';
    try {
      final result = Process.runSync(probe, ['yt-dlp']);
      if (result.exitCode == 0) {
        final path = (result.stdout as String).trim().split('\n').first.trim();
        if (path.isNotEmpty) return path;
      }
    } on ProcessException {
      // Fall through to "not found".
    }
    return null;
  }

  /// Present, and off Windows actually executable.
  ///
  /// The Linux binary is checked in on a filesystem with no permission
  /// bits to preserve, so it can arrive without its execute bit
  /// depending on how it travelled. Treating such a file as found would
  /// let it win the search and turn every resolve into a
  /// ProcessException, rather than falling through to a copy that works.
  bool _isUsable(String path) {
    final file = File(path);
    if (!file.existsSync()) return false;
    if (Platform.isWindows) return true;
    // Any of the three execute bits, 0o111.
    return file.statSync().mode & 0x49 != 0;
  }

  Future<ResolvedVideo> resolve(String input) async {
    final binary = executable;
    if (binary == null) {
      throw const YtDlpException(
        'yt-dlp was not found. Download it from Settings, or put the '
        'binary next to the app or on your PATH.',
      );
    }
    final url = _normalise(input);
    if (url == null) {
      throw const YtDlpException('That does not look like a YouTube link.');
    }

    // Every format in one call, so changing quality later is a local choice
    // rather than another process launch. yt-dlp's JSON field selection keeps
    // this to the handful of fields actually used.
    final result = await _runSignedIn(binary, [
      '--no-warnings',
      '--no-playlist',
      '--print',
      '%(.{id,title,duration,uploader,channel_id,live_status,chapters,timestamp,upload_date})j',
      '--print',
      '%(formats.:.{format_id,url,vcodec,acodec,height,fps,tbr,protocol,'
          'language,language_preference,format_note})j',
      url.toString(),
    ]);

    if (result.exitCode != 0) {
      throw YtDlpException(_readableFailure(result.stderr));
    }

    final lines = const LineSplitter()
        .convert((result.stdout as String).trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) {
      throw const YtDlpException('yt-dlp returned no streams for that video.');
    }

    final meta = jsonDecode(lines[0]) as Map<String, Object?>;
    final formats = (jsonDecode(lines[1]) as List<Object?>)
        .cast<Map<String, Object?>>();

    final videoTracks = _videoTracks(formats);
    if (videoTracks.isEmpty) {
      throw const YtDlpException(
        'No playable video streams were found for that video.',
      );
    }

    return ResolvedVideo(
      id: meta['id'] as String? ?? '',
      title: meta['title'] as String? ?? 'Untitled',
      uploader: meta['uploader'] as String?,
      channelId: meta['channel_id'] as String?,
      duration: switch (meta['duration']) {
        final num d => Duration(milliseconds: (d * 1000).round()),
        _ => null,
      },
      chapters: _chapters(meta['chapters']),
      publishedAt: _published(meta),
      // Only `is_live`. `post_live` — the window after a broadcast ends and
      // before its recording is published — is a finished video that happens
      // to be still processing, and badging it LIVE is the same mistake as
      // guessing from the container.
      isLive: meta['live_status'] == 'is_live',
      videoTracks: videoTracks,
      audioTracks: _audioTracks(formats),
      resolvedAt: DateTime.now(),
    );
  }

  /// `timestamp` (epoch seconds) when yt-dlp has it, else `upload_date`
  /// (`YYYYMMDD`, UTC midnight: day precision is all it knows).
  static DateTime? _published(Map<String, Object?> meta) {
    if (meta['timestamp'] case final num t) {
      return DateTime.fromMillisecondsSinceEpoch((t * 1000).round());
    }
    if (meta['upload_date'] case final String d when d.length == 8) {
      return DateTime.tryParse('${d}T00:00:00Z');
    }
    return null;
  }

  /// yt-dlp's `chapters`: `{start_time, end_time, title}`. Anything malformed
  /// is dropped rather than failing the resolve.
  static List<Chapter> _chapters(Object? raw) => [
    if (raw is List)
      for (final c in raw)
        if (c case {'start_time': final num start, 'title': final String title})
          (start: Duration(milliseconds: (start * 1000).round()), title: title),
  ];

  /// Searches YouTube, without the Data API.
  ///
  /// `search.list` costs 100 quota units against a daily 10,000 — about a
  /// hundred searches a day for everything an account does. yt-dlp reads the
  /// results page instead, which costs nothing, needs no account, and returns
  /// the duration and view count that `search.list` omits and a second call
  /// used to have to fetch.
  ///
  /// `--flat-playlist` keeps it to one page fetch: without it yt-dlp would
  /// resolve the formats of every result, which is a request each.
  Future<List<FeedVideo>> searchVideos(String query, {int limit = 25}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || executable == null) return const [];
    return _videoList('ytsearch$limit:$trimmed', limit);
  }

  Future<List<FeedVideo>> homeVideos({String? channelId}) {
    if (channelId != null && !_channelId.hasMatch(channelId)) {
      throw const YtDlpException('Invalid YouTube channel.');
    }
    return _videoList(
      channelId == null
          ? ':ytrec'
          // The channel root, not /videos: stream-only channels have no Videos
          // tab, and yt-dlp picks whichever tab the channel does have.
          : 'https://www.youtube.com/channel/$channelId',
      25,
    );
  }

  /// The signed-in viewer's subscriptions, read through the same cookies as
  /// the recommendations so one sign-in covers both. Needs those cookies: the
  /// page is empty (or an error) without them.
  Future<List<SubscribedChannel>> subscribedChannels() async {
    final lines = await _flatLines(
      'https://www.youtube.com/feed/channels',
      1000,
    );
    return [for (final line in lines) ?_channel(line)];
  }

  SubscribedChannel? _channel(String line) {
    final Map<String, Object?> entry;
    try {
      entry = jsonDecode(line) as Map<String, Object?>;
    } on FormatException {
      return null;
    }
    final id = entry['channel_id'] as String? ?? entry['id'] as String?;
    if (id == null || !_channelId.hasMatch(id)) return null;
    final avatar = switch (entry['thumbnails']) {
      [..., {'url': final String url}] => _https(url),
      _ => null,
    };
    return (
      id: id,
      title: entry['title'] as String? ?? entry['uploader'] as String? ?? id,
      avatar: avatar,
    );
  }

  static final _channelId = RegExp(r'^UC[A-Za-z0-9_-]{22}$');

  /// The first [count] top-level comments, best first, through yt-dlp's own
  /// comment extractor. Deliberately without the cookies: comments are public,
  /// and every use of the session is a chance for YouTube to rotate it.
  ///
  /// Measured on a warm yt-dlp: ~2 s, against ~7 s for the first version of
  /// this call. Almost all of the difference was not the comments: the player
  /// JS, the DASH/HLS manifests and the translated subtitles are fetched and
  /// parsed for a format list this call throws away, so `player_skip` and
  /// `skip` turn them off. There is no page token; a later page is a larger
  /// [count] and the caller drops what it already has.
  Future<List<VideoComment>> comments(
    String videoId, {
    required int count,
  }) async {
    final binary = executable;
    if (binary == null) throw const YtDlpException('yt-dlp was not found.');
    if (YoutubeLink.videoIdOf(videoId) != videoId) {
      throw const YtDlpException('Not a YouTube video id.');
    }
    final result = await _run(binary, [
      '--no-warnings',
      '--skip-download',
      '--ignore-no-formats-error',
      '--write-comments',
      // max_comments,max_parents,max_replies,max_replies_per_thread: no replies.
      '--extractor-args',
      'youtube:max_comments=$count,$count,0,0;comment_sort=top;'
          'player_skip=js;skip=dash,hls,translated_subs',
      '--dump-single-json',
      'https://www.youtube.com/watch?v=$videoId',
    ]);
    if (result.exitCode != 0) {
      throw YtDlpException(_readableFailure(result.stderr));
    }
    final Object? info;
    try {
      info = jsonDecode((result.stdout as String).trim());
    } on FormatException {
      throw const YtDlpException('yt-dlp returned no comment data.');
    }
    return [
      if (info is Map<String, Object?>)
        for (final entry in info['comments'] as List<Object?>? ?? const [])
          if (entry is Map<String, Object?> && entry['parent'] == 'root')
            ?_comment(entry),
    ];
  }

  /// What a list leaves off a card: the date and likes. One watch-page
  /// extraction, with the same trimming as [comments]; costs a process launch,
  /// so callers keep the answer.
  Future<VideoDetails> videoDetails(String videoId) async {
    final binary = executable;
    if (binary == null) throw const YtDlpException('yt-dlp was not found.');
    if (YoutubeLink.videoIdOf(videoId) != videoId) {
      throw const YtDlpException('Not a YouTube video id.');
    }
    final result = await _run(binary, [
      '--no-warnings',
      '--skip-download',
      '--ignore-no-formats-error',
      '--extractor-args',
      'youtube:player_client=web_safari;player_skip=js;skip=dash,hls,translated_subs',
      '--dump-single-json',
      'https://www.youtube.com/watch?v=$videoId',
    ]);
    if (result.exitCode != 0) {
      throw YtDlpException(_readableFailure(result.stderr));
    }
    final Object? info;
    try {
      info = jsonDecode((result.stdout as String).trim());
    } on FormatException {
      throw const YtDlpException('yt-dlp returned no video data.');
    }
    if (info is! Map<String, Object?>) {
      throw const YtDlpException('yt-dlp returned no video data.');
    }
    final seconds = (info['timestamp'] as num?)?.toInt();
    final day = info['upload_date'] as String?; // YYYYMMDD, when no timestamp
    return (
      publishedAt: seconds != null
          ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)
          : day != null && day.length == 8
          ? DateTime.tryParse(day)
          : null,
      viewCount: (info['view_count'] as num?)?.toInt(),
      likeCount: (info['like_count'] as num?)?.toInt(),
      dislikeCount: null, // not YouTube's to give; see ReturnYoutubeDislike
    );
  }

  VideoComment? _comment(Map<String, Object?> entry) {
    final id = entry['id'] as String?;
    if (id == null) return null;
    final seconds = (entry['timestamp'] as num?)?.toInt();
    return VideoComment(
      id: id,
      author: entry['author'] as String? ?? 'Someone',
      text: entry['text'] as String? ?? '',
      publishedAt: seconds == null
          ? DateTime.now()
          : DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
      authorAvatarUrl: _https(entry['author_thumbnail']),
      likeCount: (entry['like_count'] as num?)?.toInt() ?? 0,
    );
  }

  /// A channel's picture, which yt-dlp reports only on the channel page — the
  /// thumbnails of a video's own answer are the video's. Null when the channel
  /// has none. Costs a process launch, so callers keep the answer.
  Future<String?> channelAvatar(String channelId) async {
    final binary = executable;
    if (binary == null) throw const YtDlpException('yt-dlp was not found.');
    if (!_channelId.hasMatch(channelId)) return null;
    final result = await _run(binary, [
      '--no-warnings',
      '--flat-playlist',
      // Item 0 is nothing: only the channel's own metadata is wanted.
      '--playlist-items',
      '0',
      '--dump-single-json',
      'https://www.youtube.com/channel/$channelId',
    ]);
    if (result.exitCode != 0) {
      throw YtDlpException(_readableFailure(result.stderr));
    }
    try {
      final info = jsonDecode((result.stdout as String).trim());
      if (info is! Map<String, Object?>) return null;
      for (final thumbnail
          in info['thumbnails'] as List<Object?>? ?? const []) {
        if (thumbnail is Map<String, Object?> &&
            thumbnail['id'] == 'avatar_uncropped') {
          return _https(thumbnail['url']);
        }
      }
    } on FormatException {
      // Falls through: no picture is not an error.
    }
    return null;
  }

  /// yt-dlp reports some image URLs protocol-relative (`//yt3...`).
  static String? _https(Object? url) {
    if (url is! String) return null;
    final uri = Uri.tryParse(url.startsWith('//') ? 'https:$url' : url);
    return uri != null && uri.scheme == 'https' ? '$uri' : null;
  }

  /// The cookie jar yt-dlp reads from a Firefox-family profile directory, as
  /// Netscape text. yt-dlp is the reader because it already handles Gecko's
  /// database on every OS, which a hand-rolled SQLite read would not.
  Future<String> exportCookies(String profile) async {
    final binary = executable;
    if (binary == null) throw const YtDlpException('yt-dlp was not found.');
    final dir = await Directory.systemTemp.createTemp('viewmux_export_');
    try {
      final out = File('${dir.path}/cookies.txt');
      // Any cheap request will do; yt-dlp saves the jar it loaded on exit.
      final result = await _run(binary, [
        '--cookies-from-browser',
        'firefox:$profile',
        '--cookies',
        out.path,
        '--flat-playlist',
        '--playlist-items',
        '0',
        'https://www.youtube.com/feed/channels',
      ]);
      if (!out.existsSync()) {
        throw YtDlpException(_readableFailure(result.stderr));
      }
      return await out.readAsString();
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<List<FeedVideo>> _videoList(String source, int limit) async => [
    for (final line in await _flatLines(source, limit)) ?_searchResult(line),
  ];

  /// One JSON object per line, and a malformed line is one missing entry
  /// rather than a failed request.
  Future<List<String>> _flatLines(String source, int limit) async {
    final binary = executable;
    if (binary == null) throw const YtDlpException('yt-dlp was not found.');
    final result = await _runSignedIn(binary, [
      '--flat-playlist',
      '--playlist-end',
      '$limit',
      '--dump-json',
      source,
    ]);
    final lines = const LineSplitter().convert(
      (result.stdout as String).trim(),
    );
    // yt-dlp only warns about a dead session and carries on signed out, which
    // for a feed means nothing, or an error about a page that does not exist.
    // Search still works signed out, so only a failure or an empty answer is
    // blamed on it.
    if ((result.exitCode != 0 || lines.every((l) => l.trim().isEmpty)) &&
        (result.stderr as String).contains('cookies are no longer valid')) {
      throw const YtDlpException(
        'Your YouTube sign-in has expired. Open Settings and sign in to '
        'YouTube again.',
      );
    }
    if (result.exitCode != 0) {
      throw YtDlpException(_readableFailure(result.stderr));
    }
    return [
      for (final line in lines)
        if (line.trim().isNotEmpty) line,
    ];
  }

  FeedVideo? _searchResult(String line) {
    final Map<String, Object?> entry;
    try {
      entry = jsonDecode(line) as Map<String, Object?>;
    } on FormatException {
      return null;
    }
    final id = entry['id'] as String?;
    if (id == null || YoutubeLink.videoIdOf(id) != id) return null;

    return FeedVideo(
      id: id,
      title: entry['title'] as String? ?? 'Untitled',
      channelId: entry['channel_id'] as String? ?? '',
      channelTitle:
          entry['channel'] as String? ??
          entry['uploader'] as String? ??
          'Unknown channel',
      thumbnailUrl: _cardThumbnail(entry['thumbnails']),
      duration: switch (entry['duration']) {
        final num seconds when seconds > 0 => Duration(
          milliseconds: (seconds * 1000).round(),
        ),
        _ => null,
      },
      viewCount: (entry['view_count'] as num?)?.toInt(),
      isLive: entry['live_status'] == 'is_live',
    );
  }

  /// The narrowest thumbnail that still covers a card, or the widest there is
  /// if none does.
  ///
  /// Every pixel past the card's width is decoded and held in the image cache
  /// for nothing, so this is a memory choice as much as a bandwidth one. In
  /// flat mode yt-dlp passes YouTube's list through unsorted — narrowest
  /// first today, 360 then 720 wide — so taking the first entry happened to
  /// be right; this no longer depends on that order. Entries without a width
  /// are a last resort, in the order given.
  String? _cardThumbnail(Object? thumbnails) {
    final candidates = [
      for (final t in (thumbnails as List<Object?>? ?? const []))
        if (t case {'url': final String url})
          (
            url: url,
            width: switch (t) {
              {'width': final num width} => width.toInt(),
              _ => null,
            },
          ),
    ];
    final sized = [
      for (final c in candidates)
        if (c.width case final width?) (url: c.url, width: width),
    ]..sort((a, b) => a.width.compareTo(b.width));
    if (sized.isEmpty) return candidates.firstOrNull?.url;
    return sized
        .firstWhere(
          (c) => c.width >= _cardThumbnailWidth,
          orElse: () => sized.last,
        )
        .url;
  }

  /// A card's width in `VideoGrid`, which keeps columns near 320 px and adds
  /// one rather than stretching them.
  static const _cardThumbnailWidth = 320;

  /// Playable video formats, best first, one entry per resolution/codec pair.
  ///
  /// HLS is included, unlike for audio: YouTube keeps its highest video
  /// bitrates there — 1080p60 H.264 at 7.4 Mbps against 3.2 on the plain file,
  /// and 4K VP9 at 28 against 17 — and every HLS video format it offers is
  /// video-only, so they pair with a separate audio track like any other.
  List<VideoTrack> _videoTracks(List<Map<String, Object?>> formats) {
    final candidates = formats
        .where(_isPlayableProtocol)
        .where((f) => _codec(f, 'vcodec') != null && f['height'] != null)
        .map(
          (f) => VideoTrack(
            formatId: f['format_id']! as String,
            url: Uri.parse(f['url']! as String),
            codec: _codec(f, 'vcodec'),
            height: (f['height'] as num?)?.toInt(),
            fps: (f['fps'] as num?)?.round(),
            bitrateKbps: (f['tbr'] as num?)?.toDouble(),
            hasAudio: _codec(f, 'acodec') != null,
            isAdaptive: _isHls(f),
            note: f['format_note'] as String?,
          ),
        )
        .toList();

    // Same picture at several bitrates collapses to the best of the group.
    final best = <String, VideoTrack>{};
    for (final track in candidates) {
      final current = best[track.groupKey];
      if (current == null ||
          (track.bitrateKbps ?? 0) > (current.bitrateKbps ?? 0)) {
        best[track.groupKey] = track;
      }
    }

    return best.values.toList()..sort((a, b) {
      final byHeight = (b.height ?? 0).compareTo(a.height ?? 0);
      if (byHeight != 0) return byHeight;
      final byFps = (b.fps ?? 0).compareTo(a.fps ?? 0);
      if (byFps != 0) return byFps;
      return (b.bitrateKbps ?? 0).compareTo(a.bitrateKbps ?? 0);
    });
  }

  /// Selectable audio, one entry per language, original first.
  ///
  /// YouTube publishes a dub as another audio format on the same video, and a
  /// popular upload can carry a hundred of them at near-identical bitrates —
  /// so "best audio" has to mean a language, not a number. Which protocol
  /// carries them is decided inside: it is a throughput question, not a
  /// quality one.
  List<AudioTrack> _audioTracks(List<Map<String, Object?>> formats) {
    final audioOnly = formats
        .where(_isAudioOnly)
        // The `-drc` duplicates are dynamic-range-compressed variants of the
        // same stream; prefer the untouched one.
        .where((f) => !(f['format_id']! as String).endsWith('-drc'));

    final plain = audioOnly.where(_isPlainHttp).toList();
    final hls = audioOnly.where(_isHls).toList();

    // HLS wherever it offers the same languages, because YouTube throttles
    // the plain files and does not throttle segments.
    //
    // A plain progressive URL is served at roughly twice the stream's own
    // bitrate — measured at 1.97x on a 129 kbps audio track and again on a
    // 3.2 Mbps video one — while the same audio fetched as HLS segments runs
    // unthrottled: 494 KB/s against 31.9 KB/s, fifteen times faster. Playback
    // needs picture *and* sound, so a throttled audio track pins the whole
    // read-ahead to 2x realtime however fast the video arrives. That alone
    // was why buffering crawled.
    //
    // Plain files were preferred here originally on the belief that the HLS
    // renditions carried no language metadata. That is true only of a video
    // with nothing to label: on a dubbed one YouTube publishes a rendition
    // per language, tagged exactly as the plain formats are, down to the
    // `language_preference` that marks the original. So the guard is
    // coverage, not dubbing — fall back to the plain files only if HLS would
    // cost a language the viewer could otherwise have picked.
    final chosen =
        hls.isNotEmpty &&
            hls
                .map((f) => f['language'])
                .toSet()
                .containsAll(plain.map((f) => f['language']).toSet())
        ? hls
        : plain;

    final candidates = chosen.map(
      (f) => AudioTrack(
        formatId: f['format_id']! as String,
        url: Uri.parse(f['url']! as String),
        codec: _codec(f, 'acodec'),
        bitrateKbps: (f['tbr'] as num?)?.toDouble(),
        language: f['language'] as String?,
        // yt-dlp marks the published track with a preference of 10 and
        // every dub with -1, which beats matching "original" in prose.
        isOriginal: ((f['language_preference'] as num?)?.toInt() ?? 0) > 0,
        isAdaptive: _isHls(f),
        note: f['format_note'] as String?,
      ),
    );

    final best = <String, AudioTrack>{};
    for (final track in candidates) {
      final current = best[track.groupKey];
      // `>=`, not `>`: yt-dlp lists formats worst first, so when a tie has to
      // be broken its order is the answer. A live stream needs that — its two
      // renditions are `Default, low` and `Default, high` and neither carries
      // a bitrate to compare.
      if (current == null ||
          (track.bitrateKbps ?? 0) >= (current.bitrateKbps ?? 0)) {
        best[track.groupKey] = track;
      }
    }

    return best.values.toList()..sort((a, b) {
      if (a.isOriginal != b.isOriginal) return a.isOriginal ? -1 : 1;
      return a.label.compareTo(b.label);
    });
  }

  /// Anything libmdk can open directly: a plain file or an HLS playlist.
  bool _isPlayableProtocol(Map<String, Object?> format) {
    if (format['url'] is! String) return false;
    final protocol = format['protocol'] as String? ?? '';
    return protocol.startsWith('http') || protocol.startsWith('m3u8');
  }

  /// An audio-only format, whichever protocol carries it.
  ///
  /// Tested on the *absent video* codec rather than the present audio one:
  /// yt-dlp writes `vcodec: none` on every audio format, but omits `acodec`
  /// entirely from a live stream's HLS renditions, which it cannot know
  /// without reading a segment.
  bool _isAudioOnly(Map<String, Object?> format) =>
      format['url'] is String &&
      format['vcodec'] == 'none' &&
      format['height'] == null;

  /// A plain file rather than a playlist. For audio this is the fallback, not
  /// the preference — see [_audioTracks]: YouTube throttles these to about
  /// twice the stream's bitrate and does not throttle segments.
  bool _isPlainHttp(Map<String, Object?> format) =>
      format['url'] is String &&
      (format['protocol'] as String? ?? '').startsWith('http');

  bool _isHls(Map<String, Object?> format) =>
      (format['protocol'] as String? ?? '').startsWith('m3u8');

  /// yt-dlp writes the string `none` rather than omitting an absent codec.
  String? _codec(Map<String, Object?> format, String key) =>
      switch (format[key]) {
        final String c when c.isNotEmpty && c != 'none' => c,
        _ => null,
      };

  /// Accepts a full watch URL, a youtu.be or shorts link, or a bare id.
  Uri? _normalise(String input) => switch (YoutubeLink.videoIdOf(input)) {
    final id? => Uri.parse(YoutubeLink.watchUrl(id)),
    _ => null,
  };

  String _readableFailure(Object? stderr) {
    final text = '$stderr'.trim();
    // yt-dlp prefixes its own diagnostics; the last one is the useful one.
    final line = const LineSplitter()
        .convert(text)
        .lastWhere((l) => l.contains('ERROR'), orElse: () => text);
    if (line.isEmpty) return 'yt-dlp could not resolve that video.';
    // Cookie extraction is the most common new failure once it is switched on,
    // and the raw message rarely says which knob to turn.
    if (session != null && line.toLowerCase().contains('cookie')) {
      return '$line\n\nCheck Settings → YouTube Account: the sign-in may have '
          'expired.';
    }
    return line;
  }
}
