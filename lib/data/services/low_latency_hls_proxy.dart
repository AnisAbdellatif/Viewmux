import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:kicksdk/io.dart' as sdk;

import '../../domain/models/live_wall_clock.dart';

/// Serves live HLS playlists to libmdk with their prefetched segments made
/// visible, which is what low latency on Kick (and Twitch) is made of.
///
/// AWS IVS, which serves both, lists the segments still being encoded at the
/// end of each playlist as `#EXT-X-PREFETCH:<url>`. Fetching one returns the
/// segment as it is produced, so a player that reads them sits a couple of
/// seconds behind the broadcaster. FFmpeg's HLS demuxer does not know the tag
/// and skips it: it starts three *finished* segments back and never reads
/// past the last finished one, which on Kick's 2–4 second segments is ten
/// seconds or more behind.
///
/// This rewrites each prefetch line into an ordinary segment entry — the same
/// trick streamlink uses for Twitch — and hands libmdk a loopback URL for the
/// rewritten playlist. Only the playlist passes through here: segment URLs
/// are made absolute and point straight at the CDN, so video data never
/// does — unless a bandwidth cap is set (see [maxBytesPerSecond]).
///
/// It is not an open proxy. It serves only playlists registered through
/// [wrap], under unguessable tokens, and listens on loopback only.
final class LowLatencyHlsProxy {
  LowLatencyHlsProxy({HttpClient? client, this.maxBytesPerSecond})
    : _client = client ?? (HttpClient()..connectionTimeout = _timeout);

  final HttpClient _client;

  /// The viewer's hard cap, read on every playlist reload, or null for none.
  /// With a cap, segments are fetched through here and handed to libmdk no
  /// faster than this; without one they go straight to the CDN. HLS segments
  /// arrive in bursts — a 2 MB segment in 0.15 s is 100 Mbps — and only
  /// pacing the body can flatten that: neither libmdk nor FFmpeg has a
  /// rate-limit option. Pacing applies per segment request, which is enough
  /// while the demuxer reads one at a time (`http_multiple` is off for live).
  final int? Function()? maxBytesPerSecond;

  /// Segment and file URLs handed out under a cap, and their tokens. Capped by
  /// insertion order so a broadcast watched for hours cannot grow the map for
  /// ever. It has to be roomy: a recording's playlist lists every segment and
  /// the viewer can seek to any of them, so a token evicted too soon is a 404
  /// in the middle of a video (a few hours of 5 s segments, video and audio,
  /// is under 6,000).
  static const _maxSegments = 20000;
  final _segmentTokens = <Uri, String>{};
  final _segments = <String, _Target>{};

  /// One line shared by every request, so video and audio, the prefetch
  /// connection and several tabs add up to the cap instead of each getting it.
  final _pace = Stopwatch()..start();
  Duration _lineFree = Duration.zero;

  /// Same honest User-Agent as `KickApiClient`, for the same Cloudflare
  /// reason.
  static const _userAgent = 'Viewmux/1.0';

  /// FFmpeg reloads a live playlist roughly once a segment; a reload that
  /// takes longer than this has already cost more than it can win back.
  static const _timeout = Duration(seconds: 5);

  /// Never pruned. Entries are a URL each, and a variant that has not been
  /// requested for an hour is still the one a quality switch will ask for —
  /// dropping it would break that switch with a 404 deep inside FFmpeg.
  final _upstreams =
      <
        String,
        ({Uri url, bool prefetch, LiveWallClock? clock, bool honestAgent})
      >{};

  Future<HttpServer>? _server;
  final _random = Random.secure();

  /// A loopback URL that serves [upstream], with its prefetch segments listed
  /// when [prefetch] is true (low latency) and left alone otherwise — a cap
  /// alone must not change how far behind the broadcast plays.
  ///
  /// [clock], when given, learns from every playlist served where the playhead
  /// is on the broadcaster's wall clock.
  ///
  /// [honestAgent] sends Kick the same `Viewmux/1.0` as everywhere else (see
  /// [_userAgent]); false hands upstream the player's own User-Agent, which is
  /// what googlevideo has always been asked with.
  Future<Uri> wrap(
    Uri upstream, {
    bool prefetch = true,
    LiveWallClock? clock,
    bool honestAgent = true,
  }) async {
    final server = await (_server ??= _start());
    final token = _newToken();
    _upstreams[token] = (
      url: upstream,
      prefetch: prefetch,
      clock: clock,
      honestAgent: honestAgent,
    );
    return _local(server, '/$token.m3u8');
  }

  /// A loopback URL for a plain media file (a progressive YouTube format),
  /// served with the same pacing as a segment. No extension on the path: the
  /// container is whatever the bytes say, and a wrong guess from the name
  /// would only bias FFmpeg's probe.
  Future<Uri> wrapFile(Uri upstream) async {
    final server = await (_server ??= _start());
    return _segmentUri(server, upstream, honestAgent: false, extension: '');
  }

  String _newToken() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Uri _local(HttpServer server, String path) => Uri(
    scheme: 'http',
    host: server.address.address,
    port: server.port,
    path: path,
  );

  /// [extension] keeps what the playlist named — FFmpeg's HLS demuxer judges
  /// a segment partly by it, and fragmented MP4 is not `.ts` — falling back to
  /// `.ts`, which is all Kick ever serves.
  Uri _segmentUri(
    HttpServer server,
    Uri upstream, {
    bool honestAgent = true,
    String? extension,
  }) {
    final token = _segmentTokens.putIfAbsent(upstream, () {
      final token = _newToken();
      _segments[token] = (url: upstream, honestAgent: honestAgent);
      if (_segments.length > _maxSegments) {
        final oldest = _segments.keys.first;
        _segmentTokens.remove(_segments.remove(oldest)?.url);
      }
      return token;
    });
    final ext = extension ?? _extensionOf(upstream) ?? '.ts';
    return _local(server, '/s/$token$ext');
  }

  static String? _extensionOf(Uri url) {
    final name = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot);
    return RegExp(r'^\.[A-Za-z0-9]{1,5}$').hasMatch(ext) ? ext : null;
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    _client.close(force: true);
    if (server != null) await (await server).close(force: true);
  }

  Future<HttpServer> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => unawaited(_serve(request)));
    return server;
  }

  Future<void> _serve(HttpRequest request) async {
    if (request.uri.path.startsWith('/s/')) return _serveSegment(request);
    final response = request.response;
    final path = request.uri.path;
    final token = path.startsWith('/') && path.endsWith('.m3u8')
        ? path.substring(1, path.length - '.m3u8'.length)
        : null;
    final entry = _upstreams[token];
    try {
      if (request.method != 'GET' || entry == null) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final upstream = entry.url;
      final requestedAt = DateTime.now().toUtc();
      final playlist = await _fetch(upstream);
      final fetchedAt = DateTime.now().toUtc();
      final capped = (maxBytesPerSecond?.call() ?? 0) > 0;
      final server = await _server!;
      response.headers.contentType = ContentType(
        'application',
        'vnd.apple.mpegurl',
        charset: 'utf-8',
      );
      final rewritten = rewritePrefetch(
        playlist,
        base: upstream,
        prefetch: entry.prefetch,
        mapSegment: capped
            ? (u) => _segmentUri(server, u, honestAgent: entry.honestAgent)
            : null,
      );
      if (entry.clock case final clock?) {
        final timeline = parseTimeline(rewritten);
        clock.observe(
          starts: timeline.starts,
          // Kept in step with `live_start_index` in FvpPlayer.open.
          startIndex: entry.prefetch ? -2 : -1,
          serverTime: timeline.serverTime,
          // The server stamped its time somewhere inside the round trip.
          fetchedAt: requestedAt.add(fetchedAt.difference(requestedAt) ~/ 2),
        );
      }
      response.write(rewritten);
    } on Exception {
      // FFmpeg treats a failed reload as transient and asks again; a gateway
      // error says what happened without inventing a playlist.
      response.statusCode = HttpStatus.badGateway;
    } finally {
      // The player may already have hung up — a closed tab, a quality
      // switch — and nothing awaits _serve to catch that.
      try {
        await response.close();
      } on Exception {
        // Nobody left to answer.
      }
    }
  }

  /// Streams one segment, or a whole file, to libmdk at no more than the cap.
  /// Awaiting the sleep between chunks also stops reading from upstream, so TCP
  /// pushes the limit back and it is the wire rate that is capped, not just
  /// ours. A `Range` is passed on and the answer's range headers copied back:
  /// FFmpeg reads a plain file by range and seeks by asking again.
  Future<void> _serveSegment(HttpRequest request) async {
    final response = request.response;
    final name = request.uri.path.substring('/s/'.length);
    final target = request.method == 'GET'
        ? _segments[name.split('.').first]
        : null;
    HttpClientRequest? out;
    try {
      if (target == null) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      out = await _client.getUrl(target.url);
      out.headers.set(
        HttpHeaders.userAgentHeader,
        target.honestAgent
            ? _userAgent
            : request.headers.value(HttpHeaders.userAgentHeader) ?? _userAgent,
      );
      if (request.headers.value(HttpHeaders.rangeHeader) case final range?) {
        out.headers.set(HttpHeaders.rangeHeader, range);
      }
      final from = await out.close();
      response.statusCode = from.statusCode;
      final type = from.headers.contentType;
      if (type != null) response.headers.contentType = type;
      for (final header in const [
        HttpHeaders.contentRangeHeader,
        HttpHeaders.acceptRangesHeader,
      ]) {
        if (from.headers.value(header) case final value?) {
          response.headers.set(header, value);
        }
      }
      // -1 when upstream did not say, which leaves the answer chunked.
      response.contentLength = from.contentLength;
      await for (final chunk in from) {
        response.add(chunk);
        await _paced(chunk.length);
      }
    } on Exception {
      // The player moved on (closed tab, quality switch) or the CDN dropped
      // us; either way FFmpeg asks again and nothing here can answer better.
      out?.abort();
    } finally {
      try {
        await response.close();
      } on Exception {
        // Nobody left to answer.
      }
    }
  }

  /// Waits until [bytes] fit under the cap. The cap is read each time, so a
  /// change applies to the very next chunk of a transfer already running.
  Future<void> _paced(int bytes) async {
    final rate = maxBytesPerSecond?.call() ?? 0;
    if (rate <= 0) return;
    final now = _pace.elapsed;
    if (_lineFree < now) _lineFree = now;
    _lineFree += Duration(microseconds: bytes * 1000000 ~/ rate);
    final wait = _lineFree - now;
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  Future<String> _fetch(Uri upstream) async {
    final request = await _client.getUrl(upstream).timeout(_timeout);
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    try {
      final response = await request.close().timeout(_timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}', uri: upstream);
      }
      return body;
    } on TimeoutException {
      // `timeout` only stops the waiting. The request itself carries on and
      // keeps its socket until the CDN answers, and FFmpeg asks again every
      // segment — so through an outage they would pile up, one per reload.
      request.abort();
      rethrow;
    }
  }

  /// [playlist] with every `#EXT-X-PREFETCH` turned into a segment entry, and
  /// every segment URI made absolute against [base] — the playlist is served
  /// from loopback, so a relative URI would otherwise resolve there.
  ///
  /// A prefetched segment is given the duration of the last finished one.
  /// The real length is not known until it is finished, and FFmpeg uses the
  /// figure only to pace its playlist reloads; timing comes from the stream.
  ///
  /// Media sequence numbers stay consistent across reloads: the prefetched
  /// segments take the numbers after the last finished one, which are the
  /// numbers they carry once the next playlist lists them as finished.
  ///
  /// The rewrite itself is kicksdk's. [prefetch] false drops the prefetch
  /// entries first, so a bandwidth cap alone does not change how far behind
  /// playback is. [mapSegment], when given, then rewrites every segment URL —
  /// how a cap routes them through here.
  static String rewritePrefetch(
    String playlist, {
    required Uri base,
    bool prefetch = true,
    Uri Function(Uri)? mapSegment,
  }) {
    final source = prefetch
        ? playlist
        : const LineSplitter()
              .convert(playlist)
              .where((l) => !l.trim().startsWith('#EXT-X-PREFETCH'))
              .join('\n');
    final rewritten = sdk.Website.rewriteHlsPrefetch(base.toString(), source);
    if (mapSegment == null) return rewritten;
    return '${const LineSplitter().convert(rewritten).map((line) {
      final entry = line.trim();
      // Fragmented MP4 names its init segment in a tag, not on a line of its
      // own; left alone it would resolve against loopback and 404.
      if (entry.startsWith('#EXT-X-MAP:')) {
        return line.replaceFirstMapped(RegExp(r'URI="([^"]*)"'), (m) => 'URI="${mapSegment(base.resolve(m[1]!))}"');
      }
      return entry.isEmpty || entry.startsWith('#') ? line : mapSegment(Uri.parse(entry)).toString();
    }).join('\n')}\n';
  }

  /// When each segment of [playlist] began, from its program date time, and the
  /// server's own clock if the playlist carries one. A segment with no tag of
  /// its own (a prefetched one, once rewritten) starts where the one before it
  /// ended; a playlist with no tag at all yields no starts.
  static ({List<DateTime> starts, DateTime? serverTime}) parseTimeline(
    String playlist,
  ) {
    final starts = <DateTime>[];
    DateTime? tagged, next, serverTime;
    var duration = Duration.zero;
    for (final raw in const LineSplitter().convert(playlist)) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-PROGRAM-DATE-TIME:')) {
        tagged = DateTime.tryParse(line.substring(25));
      } else if (line.startsWith('#EXTINF:')) {
        final seconds = double.tryParse(line.substring(8).split(',').first);
        duration = Duration(microseconds: ((seconds ?? 0) * 1e6).round());
      } else if (line.startsWith('#EXT-X-DATERANGE:')) {
        final epoch = RegExp(r'X-SERVER-TIME="([\d.]+)"').firstMatch(line);
        final s = double.tryParse(epoch?.group(1) ?? '');
        if (s != null) {
          serverTime = DateTime.fromMicrosecondsSinceEpoch(
            (s * 1e6).round(),
            isUtc: true,
          );
        }
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        final start = tagged ?? next;
        if (start == null) return (starts: const [], serverTime: serverTime);
        starts.add(start);
        next = start.add(duration);
        tagged = null;
      }
    }
    return (starts: starts, serverTime: serverTime);
  }
}

typedef _Target = ({Uri url, bool honestAgent});
