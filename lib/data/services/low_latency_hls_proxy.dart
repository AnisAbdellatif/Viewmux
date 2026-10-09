import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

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
/// does.
///
/// It is not an open proxy. It serves only playlists registered through
/// [wrap], under unguessable tokens, and listens on loopback only.
final class LowLatencyHlsProxy {
  LowLatencyHlsProxy({HttpClient? client})
    : _client = client ?? (HttpClient()..connectionTimeout = _timeout);

  final HttpClient _client;

  /// Same honest User-Agent as `KickApiClient`, for the same Cloudflare
  /// reason.
  static const _userAgent = 'Viewmux/1.0';

  /// FFmpeg reloads a live playlist roughly once a segment; a reload that
  /// takes longer than this has already cost more than it can win back.
  static const _timeout = Duration(seconds: 5);

  /// Never pruned. Entries are a URL each, and a variant that has not been
  /// requested for an hour is still the one a quality switch will ask for —
  /// dropping it would break that switch with a 404 deep inside FFmpeg.
  final _upstreams = <String, Uri>{};

  Future<HttpServer>? _server;
  final _random = Random.secure();

  /// A loopback URL that serves [upstream] with its prefetch segments listed.
  Future<Uri> wrap(Uri upstream) async {
    final server = await (_server ??= _start());
    final token = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _upstreams[token] = upstream;
    return Uri(
      scheme: 'http',
      host: server.address.address,
      port: server.port,
      path: '/$token.m3u8',
    );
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
    final response = request.response;
    final path = request.uri.path;
    final token = path.startsWith('/') && path.endsWith('.m3u8')
        ? path.substring(1, path.length - '.m3u8'.length)
        : null;
    final upstream = _upstreams[token];
    try {
      if (request.method != 'GET' || upstream == null) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final playlist = await _fetch(upstream);
      response.headers.contentType = ContentType(
        'application',
        'vnd.apple.mpegurl',
        charset: 'utf-8',
      );
      response.write(rewritePrefetch(playlist, base: upstream));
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
  static String rewritePrefetch(String playlist, {required Uri base}) {
    const prefetch = '#EXT-X-PREFETCH:';
    const prefetchBreak = '#EXT-X-PREFETCH-DISCONTINUITY';
    final out = StringBuffer();
    var duration = '2.000';
    for (final raw in const LineSplitter().convert(playlist)) {
      final line = raw.trim();
      if (line.startsWith('#EXTINF:')) {
        duration = line.substring('#EXTINF:'.length).split(',').first.trim();
        out.writeln(line);
      } else if (line.startsWith(prefetchBreak)) {
        out.writeln('#EXT-X-DISCONTINUITY');
      } else if (line.startsWith(prefetch)) {
        out
          ..writeln('#EXTINF:$duration,live')
          ..writeln(base.resolve(line.substring(prefetch.length).trim()));
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        out.writeln(base.resolve(line));
      } else {
        out.writeln(line);
      }
    }
    return out.toString();
  }
}
