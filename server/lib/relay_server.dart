/// HTTP front for the web app's one server-side need: Kick's HLS *master*
/// playlist, which answers CORS only for kick.com-ish origins. Everything
/// after it (variant playlists, segments) is CORS-open, so video bytes never
/// pass through here. Also `/healthz` and optional static hosting.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';

import 'tracker_proxy.dart';

/// Runtime configuration, read from env by `bin/relay.dart`.
final class RelayConfig {
  const RelayConfig({
    this.host = '0.0.0.0',
    this.port = 8787,
    this.allowedOrigins,
    this.hlsRatePerMin = 60,
    this.staticDir,
    this.trustProxy = false,
    this.proxyHops = 1,
    this.trackerKey = '',
  });

  final String host;
  final int port;

  /// Exact origins allowed to fetch playlists; null means dev origins only.
  final List<String>? allowedOrigins;
  final int hlsRatePerMin;
  final String? staticDir;
  final bool trustProxy;

  /// Trusted proxies in front of the relay; the client is that many hops from
  /// the right of X-Forwarded-For (Caddy + kamal-proxy: 2).
  final int proxyHops;

  /// KickTracker read-API key for `/tracker/`; empty answers 503.
  final String trackerKey;

  factory RelayConfig.fromEnv(Map<String, String> env) {
    final origins = env['ALLOWED_ORIGINS']
        ?.split(',')
        .map((o) => o.trim())
        .where((o) => o.isNotEmpty)
        .toList();
    return RelayConfig(
      host: env['HOST'] ?? '0.0.0.0',
      port: int.tryParse(env['PORT'] ?? '') ?? 8787,
      allowedOrigins: origins == null || origins.isEmpty ? null : origins,
      hlsRatePerMin: int.tryParse(env['HLS_RATE_PER_MIN'] ?? '') ?? 60,
      staticDir: (env['STATIC_DIR'] ?? '').isEmpty ? null : env['STATIC_DIR'],
      trustProxy: (int.tryParse(env['TRUST_PROXY'] ?? '') ?? 0) > 0,
      proxyHops: int.tryParse(env['TRUST_PROXY'] ?? '') ?? 1,
      trackerKey: env['KICKTRACKER_KEY'] ?? '',
    );
  }
}

final _devOrigin = RegExp(r'^http://(localhost|127\.0\.0\.1)(:\d{1,5})?$');

/// Whether a browser at [origin] may call us. A missing Origin is refused
/// here; the HLS route treats "no Origin" (same-origin fetch) separately.
bool originAllowed(String? origin, List<String>? allowed) {
  if (origin == null) return false;
  if (allowed == null) return _devOrigin.hasMatch(origin);
  return allowed.contains(origin);
}

final _slugRe = RegExp(r'^[A-Za-z0-9_-]{1,40}$');

/// The lower-cased channel slug, or null. It is the only request input that
/// ever reaches Kick: a URL taken from the request would be an open proxy.
String? parseSlug(String s) => _slugRe.hasMatch(s) ? s.toLowerCase() : null;

/// Defence in depth: the master URL comes from Kick's JSON, but we still only
/// fetch https on IVS's own domain.
bool masterUrlAllowed(Uri u) =>
    u.scheme == 'https' &&
    (u.host == 'live-video.net' || u.host.endsWith('.live-video.net'));

/// A channel's JSON mapped to what we do next.
sealed class ChannelPlan {}

final class PlayAt extends ChannelPlan {
  PlayAt(this.master);
  final Uri master;
}

final class Refuse extends ChannelPlan {
  Refuse(this.status, this.body);
  final int status;
  final String body;
}

/// Mirrors the web client's `live` rule: a non-null `livestream` object plus
/// a usable `playback_url`.
ChannelPlan planChannel(int status, String body) {
  if (status == 404) return Refuse(404, 'unknown channel');
  if (status != 200) return Refuse(502, 'kick answered $status');
  final Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    return Refuse(502, 'bad channel data');
  }
  if (json is! Map) return Refuse(502, 'bad channel data');
  final pb = json['playback_url'];
  if (json['livestream'] is! Map || pb is! String || pb.isEmpty) {
    return Refuse(404, 'offline');
  }
  final u = Uri.tryParse(pb);
  if (u == null || !masterUrlAllowed(u)) {
    return Refuse(502, 'unexpected playback host');
  }
  return PlayAt(u);
}

/// What [HlsResolver] hands the HTTP layer.
final class HlsResult {
  const HlsResult(this.status, this.body);
  final int status;

  /// The playlist for 200, else a short text.
  final String body;
}

typedef FetchResult = ({int status, String body});

/// One GET; throws on network error, timeout or a body over [maxBytes].
typedef Fetcher = Future<FetchResult> Function(Uri url, int maxBytes);

/// The real fetcher: honest app UA (Kick's Cloudflare rejects a faked browser
/// one), https only, no redirects (they could leave the allowed hosts).
Future<FetchResult> httpFetch(Uri url, int maxBytes) async {
  if (url.scheme != 'https') throw ArgumentError('https only');
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..userAgent = 'Viewmux/1.0';
  try {
    final req = await client.getUrl(url).timeout(const Duration(seconds: 10));
    req.followRedirects = false;
    final res = await req.close().timeout(const Duration(seconds: 10));
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 10))) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) throw StateError('body too large');
    }
    return (
      status: res.statusCode,
      body: utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  } finally {
    client.close(force: true);
  }
}

/// Slug -> master playlist, cached briefly and coalesced so many viewers or
/// a reload loop cost Kick one request pair per [ttl].
final class HlsResolver {
  HlsResolver(
    this._fetch, {
    this.ttl = const Duration(seconds: 5),
    DateTime Function()? now,
    void Function(String)? log,
  }) : _now = now ?? DateTime.now,
       _log = log ?? ((_) {});

  static const maxPlaylistBytes = 256 * 1024;
  static const _maxChannelBytes = 2 * 1024 * 1024;

  final Fetcher _fetch;
  final Duration ttl;
  final DateTime Function() _now;
  final void Function(String) _log;
  final _cache = <String, (DateTime, HlsResult)>{};
  final _inflight = <String, Future<HlsResult>>{};

  Future<HlsResult> resolve(String slug) {
    final hit = _cache[slug];
    if (hit != null && _now().difference(hit.$1) < ttl) {
      return Future.value(hit.$2);
    }
    return _inflight[slug] ??= _load(slug).whenComplete(() {
      _inflight.remove(slug);
    });
  }

  Future<HlsResult> _load(String slug) async {
    final HlsResult result;
    try {
      result = await _fetchMaster(slug);
    } on Object catch (e) {
      // Type only: messages could carry URLs, and the URL carries the token.
      _log('hls $slug: upstream failure (${e.runtimeType})');
      return const HlsResult(502, 'upstream unavailable');
    }
    _log('hls $slug: ${result.status}');
    final now = _now();
    // shortcut: expiry sweep only when large, enough for random-slug floods.
    if (_cache.length > 500) {
      _cache.removeWhere((_, v) => now.difference(v.$1) >= ttl);
    }
    _cache[slug] = (now, result);
    return result;
  }

  Future<HlsResult> _fetchMaster(String slug) async {
    final ch = await _fetch(
      Uri.https('kick.com', '/api/v2/channels/$slug'),
      _maxChannelBytes,
    );
    final plan = planChannel(ch.status, ch.body);
    if (plan is Refuse) return HlsResult(plan.status, plan.body);
    final m = await _fetch((plan as PlayAt).master, maxPlaylistBytes);
    if (m.status != 200) return const HlsResult(502, 'playlist unavailable');
    return HlsResult(200, m.body);
  }
}

/// Fixed one-minute window per address.
final class RateLimiter {
  RateLimiter(this.perMinute, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final int perMinute;
  final DateTime Function() _now;
  final _windows = HashMap<String, (DateTime, int)>();

  bool allow(String ip) {
    final now = _now();
    if (_windows.length > 5000) {
      _windows.removeWhere(
        (_, w) => now.difference(w.$1) >= const Duration(minutes: 1),
      );
    }
    final w = _windows[ip];
    if (w == null || now.difference(w.$1) >= const Duration(minutes: 1)) {
      _windows[ip] = (now, 1);
      return true;
    }
    if (w.$2 >= perMinute) return false;
    _windows[ip] = (w.$1, w.$2 + 1);
    return true;
  }
}

/// The client address: the [hops]th X-Forwarded-For entry from the right (1 =
/// the one the nearest trusted proxy itself saw) when [trustProxy], else the
/// socket's peer. Fewer entries than hops falls back to the leftmost.
String clientIp(
  String peer,
  String? forwardedFor, {
  required bool trustProxy,
  int hops = 1,
}) {
  if (!trustProxy || forwardedFor == null) return peer;
  final parts = forwardedFor.split(',');
  final ip = parts[(parts.length - hops).clamp(0, parts.length - 1)].trim();
  return ip.isEmpty ? peer : ip;
}

/// Which file under the static root answers [urlPath]: a relative path, or
/// null for 404. [isFile] is asked about relative paths only. Traversal
/// (`..`, backslashes, NUL, encoded or not) is refused outright; a path with
/// no extension that is not a file falls back to index.html so
/// `https://host/<slug>` reaches the SPA.
String? resolveStatic(String urlPath, bool Function(String rel) isFile) {
  final String decoded;
  try {
    decoded = Uri.decodeComponent(urlPath);
  } on ArgumentError {
    return null;
  }
  if (decoded.contains('\u0000') || decoded.contains(r'\')) return null;
  final segments = decoded.split('/').where((s) => s.isNotEmpty).toList();
  if (segments.any((s) => s == '..' || s == '.')) return null;
  final rel = segments.isEmpty ? 'index.html' : segments.join('/');
  if (isFile(rel)) return rel;
  final last = segments.isEmpty ? '' : segments.last;
  return last.contains('.') ? null : 'index.html';
}

const _types = {
  'html': 'text/html; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'json': 'application/json; charset=utf-8',
  'wasm': 'application/wasm',
  'png': 'image/png',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
  'woff2': 'font/woff2',
  'otf': 'font/otf',
  'ttf': 'font/ttf',
};

String contentTypeFor(String rel) {
  final dot = rel.lastIndexOf('.');
  final ext = dot < 0 ? '' : rel.substring(dot + 1).toLowerCase();
  return _types[ext] ?? 'application/octet-stream';
}

/// Everything but the IVS SDK revalidates on every load (see [etagFor]):
/// main.dart.wasm and main.dart.mjs keep their names across builds, so any
/// max-age pins a stale build for that long. A 304 costs one round trip.
String cacheControlFor(String rel) =>
    // The IVS SDK's version is in its path, so a given URL never changes.
    rel.startsWith('ivs/') ? 'public, max-age=31536000, immutable' : 'no-cache';

/// Changes whenever a rebuild rewrites the file.
String etagFor(DateTime modified, int length) =>
    'W/"${modified.millisecondsSinceEpoch.toRadixString(36)}-${length.toRadixString(36)}"';

/// Text-like and wasm payloads shrink 3-4x; images are already compressed.
bool isCompressible(String rel) => const {
  'html',
  'js',
  'mjs',
  'css',
  'json',
  'wasm',
  'svg',
  'ico',
  'otf',
  'ttf',
}.contains(rel.contains('.') ? rel.split('.').last.toLowerCase() : '');

/// Extra routes mounted before static hosting (the account routes). Returns
/// whether it answered the request.
typedef ExtraRoutes = Future<bool> Function(HttpRequest req);

final _hlsPath = RegExp(r'^/hls/([^/]+)\.m3u8$');

final class RelayServer {
  RelayServer(
    this.config, {
    Fetcher fetch = httpFetch,
    TrackerFetcher trackerFetch = trackerHttpFetch,
    void Function(String)? log,
    this.extraRoutes,
  }) : _log = log ?? ((l) => stderr.writeln(l)),
       _rate = RateLimiter(config.hlsRatePerMin),
       _trackerRate = RateLimiter(config.hlsRatePerMin) {
    _resolver = HlsResolver(fetch, log: _log);
    _tracker = TrackerProxy(trackerFetch, config.trackerKey, log: _log);
  }

  final RelayConfig config;
  final ExtraRoutes? extraRoutes;
  final void Function(String) _log;
  final RateLimiter _rate;
  final RateLimiter _trackerRate;
  late final HlsResolver _resolver;
  late final TrackerProxy _tracker;
  late final HttpServer _http;

  int get port => _http.port;

  Future<void> start() async {
    _http = await HttpServer.bind(config.host, config.port);
    _log('relay listening on ${config.host}:${_http.port}');
    if (config.allowedOrigins == null) {
      _log(
        'ALLOWED_ORIGINS unset: only http://localhost:* and '
        'http://127.0.0.1:* may call /hls cross-origin',
      );
    } else {
      _log('allowed origins: ${config.allowedOrigins!.join(', ')}');
    }
    if (config.staticDir != null) _log('serving static ${config.staticDir}');
    _http.listen(
      (r) => _handle(r).catchError((Object e) {
        _log('request error: ${e.runtimeType}');
        try {
          r.response.statusCode = 500;
          r.response.close();
        } on Object {
          // Response already gone.
        }
      }),
    );
  }

  Future<void> stop() => _http.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    final path = req.uri.path;
    if (path == '/healthz') return _text(req, 200, 'ok');
    if (path.startsWith('/hls/')) return _hls(req);
    if (path.startsWith('/tracker/')) return _trackerRoute(req);
    if (await (extraRoutes?.call(req) ?? Future.value(false))) return;
    if (config.staticDir != null &&
        (req.method == 'GET' || req.method == 'HEAD')) {
      return _static(req);
    }
    return _text(req, 404, 'not found');
  }

  /// Origin check, preflight, method and rate limit, shared by the
  /// cross-origin GET routes. Returns the CORS headers to answer with, or
  /// null once it has answered itself.
  Future<Map<String, String>?> _crossOriginGet(
    HttpRequest req,
    RateLimiter rate,
  ) async {
    final origin = req.headers.value('origin');
    // No Origin = same-origin fetch (or a script): allowed, no CORS headers.
    if (origin != null && !originAllowed(origin, config.allowedOrigins)) {
      await _text(req, 403, 'origin not allowed');
      return null;
    }
    final cors = <String, String>{
      'access-control-allow-origin': ?origin,
      'vary': ?(origin == null ? null : 'Origin'),
    };
    if (req.method == 'OPTIONS') {
      await _text(req, 204, '', {
        ...cors,
        'access-control-allow-methods': 'GET',
      });
      return null;
    }
    if (req.method != 'GET') {
      await _text(req, 405, 'method not allowed', cors);
      return null;
    }
    final ip = clientIp(
      req.connectionInfo?.remoteAddress.address ?? '?',
      req.headers.value('x-forwarded-for'),
      trustProxy: config.trustProxy,
      hops: config.proxyHops,
    );
    if (!rate.allow(ip)) {
      await _text(req, 429, 'too many requests', cors);
      return null;
    }
    return cors;
  }

  Future<void> _hls(HttpRequest req) async {
    final cors = await _crossOriginGet(req, _rate);
    if (cors == null) return;
    final m = _hlsPath.firstMatch(req.uri.path);
    final slug = m == null ? null : parseSlug(m.group(1)!);
    if (slug == null) return _text(req, 404, 'unknown channel', cors);
    final r = await _resolver.resolve(slug);
    if (r.status != 200) return _text(req, r.status, r.body, cors);
    return _text(req, 200, r.body, {
      ...cors,
      'cache-control': 'no-store',
    }, 'application/vnd.apple.mpegurl');
  }

  Future<void> _trackerRoute(HttpRequest req) async {
    final cors = await _crossOriginGet(req, _trackerRate);
    if (cors == null) return;
    if (config.trackerKey.isEmpty) {
      return _text(req, 503, 'kicktracker not configured', cors);
    }
    final upstream = trackerUpstream(
      req.uri.path.substring('/tracker/'.length),
      req.uri.queryParameters,
    );
    if (upstream == null) return _text(req, 404, 'not found', cors);
    final r = await _tracker.get(upstream);
    return _text(req, r.status, r.body, {
      ...cors,
      'cache-control': 'no-store',
    }, 'application/json; charset=utf-8');
  }

  Future<void> _static(HttpRequest req) async {
    final root = Directory(config.staticDir!).absolute.path;
    final rel = resolveStatic(
      req.uri.path,
      (r) => File('$root/$r').existsSync(),
    );
    if (rel == null) return _text(req, 404, 'not found');
    final file = File('$root/$rel');
    final etag = etagFor(await file.lastModified(), await file.length());
    if (req.headers.value('if-none-match') == etag) {
      req.response
        ..statusCode = HttpStatus.notModified
        ..headers.set('etag', etag)
        ..headers.set('cache-control', cacheControlFor(rel));
      return req.response.close();
    }
    final res = req.response
      ..headers.set('etag', etag)
      ..headers.contentType = ContentType.parse(contentTypeFor(rel))
      ..headers.set('cache-control', cacheControlFor(rel))
      ..headers.set('vary', 'Accept-Encoding')
      // Cross-origin isolation: lets the --wasm build's skwasm renderer run on
      // worker threads. `credentialless` (not require-corp) so Kick's images,
      // which send no CORP, keep loading; framed pages (BetterChat) need CORP.
      ..headers.set('cross-origin-opener-policy', 'same-origin')
      ..headers.set('cross-origin-embedder-policy', 'credentialless');
    final gzipOk =
        isCompressible(rel) &&
        (req.headers.value('accept-encoding') ?? '').contains('gzip');
    if (gzipOk) {
      // Length unknown up front, so the response is chunked.
      res.headers.set('content-encoding', 'gzip');
    } else {
      res.contentLength = await file.length();
    }
    if (req.method == 'HEAD') return res.close();
    await res.addStream(
      gzipOk ? file.openRead().transform(gzip.encoder) : file.openRead(),
    );
    await res.close();
  }

  Future<void> _text(
    HttpRequest req,
    int status,
    String body, [
    Map<String, String> headers = const {},
    String? type,
  ]) async {
    final bytes = utf8.encode(body);
    final res = req.response
      ..statusCode = status
      ..headers.contentType = type == null
          ? ContentType.text
          : ContentType.parse(type)
      ..contentLength = bytes.length;
    // Headers must be set before the first byte is added.
    headers.forEach(res.headers.set);
    res.add(bytes);
    await res.close();
  }
}
