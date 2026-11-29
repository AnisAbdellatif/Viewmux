/// HTTP front for the relay: `/feed` WebSocket, `/healthz`, optional static
/// hosting of the built Flutter web app.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'chat_hub.dart';

/// Runtime configuration, read from env by `bin/relay.dart`.
final class RelayConfig {
  const RelayConfig({
    this.host = '0.0.0.0',
    this.port = 8787,
    this.allowedOrigins,
    this.maxClientsPerIp = 10,
    this.maxClients = 2000,
    this.staticDir,
    this.trustProxy = false,
  });

  final String host;
  final int port;

  /// Exact origins allowed to open the socket; null means dev origins only.
  final List<String>? allowedOrigins;
  final int maxClientsPerIp;
  final int maxClients;
  final String? staticDir;
  final bool trustProxy;

  factory RelayConfig.fromEnv(Map<String, String> env) {
    int intOf(String k, int d) => int.tryParse(env[k] ?? '') ?? d;
    final origins = env['ALLOWED_ORIGINS']
        ?.split(',')
        .map((o) => o.trim())
        .where((o) => o.isNotEmpty)
        .toList();
    return RelayConfig(
      host: env['HOST'] ?? '0.0.0.0',
      port: intOf('PORT', 8787),
      allowedOrigins: origins == null || origins.isEmpty ? null : origins,
      maxClientsPerIp: intOf('MAX_CLIENTS_PER_IP', 10),
      maxClients: intOf('MAX_CLIENTS', 2000),
      staticDir: (env['STATIC_DIR'] ?? '').isEmpty ? null : env['STATIC_DIR'],
      trustProxy: env['TRUST_PROXY'] == '1',
    );
  }
}

final _devOrigin = RegExp(r'^http://(localhost|127\.0\.0\.1)(:\d{1,5})?$');

/// Whether a browser at [origin] may open the feed. A missing Origin is
/// refused: browsers always send one on a WebSocket, so only scripts omit it.
bool originAllowed(String? origin, List<String>? allowed) {
  if (origin == null) return false;
  if (allowed == null) return _devOrigin.hasMatch(origin);
  return allowed.contains(origin);
}

/// Parses `?chatroom=&channel=`. Null when the chatroom is not a positive int;
/// a bad channel only costs the channel's own events, as in the desktop app.
FeedKey? parseFeedQuery(Map<String, String> q) {
  final chatroom = int.tryParse(q['chatroom'] ?? '');
  if (chatroom == null || chatroom <= 0) return null;
  final channel = int.tryParse(q['channel'] ?? '');
  return (
    chatroomId: chatroom,
    channelId: channel != null && channel > 0 ? channel : null,
  );
}

enum AdmitResult { ok, perIp, full }

/// Connection caps, per address and global.
final class ClientLimiter {
  ClientLimiter({required this.perIp, required this.total});
  final int perIp;
  final int total;
  final _byIp = <String, int>{};
  var _count = 0;

  AdmitResult tryAdmit(String ip) {
    if (_count >= total) return AdmitResult.full;
    if ((_byIp[ip] ?? 0) >= perIp) return AdmitResult.perIp;
    _byIp[ip] = (_byIp[ip] ?? 0) + 1;
    _count++;
    return AdmitResult.ok;
  }

  void release(String ip) {
    final n = _byIp[ip];
    if (n == null) return;
    _count--;
    if (n <= 1) {
      _byIp.remove(ip);
    } else {
      _byIp[ip] = n - 1;
    }
  }
}

/// The client address: the last X-Forwarded-For hop (the one the trusted
/// proxy itself saw) when [trustProxy], else the socket's peer.
String clientIp(String peer, String? forwardedFor, {required bool trustProxy}) {
  if (!trustProxy || forwardedFor == null) return peer;
  final last = forwardedFor.split(',').last.trim();
  return last.isEmpty ? peer : last;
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

const _noCache = {
  'index.html',
  'flutter_bootstrap.js',
  'flutter_service_worker.js',
  'version.json',
};

String cacheControlFor(String rel) => _noCache.contains(rel.split('/').last)
    ? 'no-cache'
    : 'public, max-age=3600';

final class RelayServer {
  RelayServer(this.config, this.hub, {void Function(String)? log})
    : _log = log ?? ((l) => stderr.writeln(l)),
      _limiter = ClientLimiter(
        perIp: config.maxClientsPerIp,
        total: config.maxClients,
      );

  final RelayConfig config;
  final ChatHub hub;
  final void Function(String) _log;
  final ClientLimiter _limiter;
  late final HttpServer _http;
  final _sockets = <WebSocket>{};

  /// WebSocket frames bigger than this are not the relay's protocol.
  static const maxFrameBytes = 4096;

  int get port => _http.port;

  Future<void> start() async {
    _http = await HttpServer.bind(config.host, config.port);
    _log('relay listening on ${config.host}:${_http.port}');
    if (config.allowedOrigins == null) {
      _log(
        'ALLOWED_ORIGINS unset: only http://localhost:* and '
        'http://127.0.0.1:* may open /feed',
      );
    } else {
      _log('allowed origins: ${config.allowedOrigins!.join(', ')}');
    }
    if (config.staticDir != null) _log('serving static ${config.staticDir}');
    _http.listen(
      (r) => _handle(r).catchError((Object e) {
        _log('request error: $e');
        try {
          r.response.statusCode = 500;
          r.response.close();
        } on Object {
          // Response already gone.
        }
      }),
    );
  }

  Future<void> stop() async {
    hub.closeAll();
    for (final s in _sockets.toList()) {
      await s.close(WebSocketStatus.goingAway);
    }
    await _http.close(force: true);
  }

  Future<void> _handle(HttpRequest req) async {
    final path = req.uri.path;
    if (path == '/healthz') return _text(req, 200, 'ok');
    if (path == '/feed') return _feed(req);
    if (config.staticDir != null &&
        (req.method == 'GET' || req.method == 'HEAD')) {
      return _static(req);
    }
    return _text(req, 404, 'not found');
  }

  Future<void> _feed(HttpRequest req) async {
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      return _text(req, 400, 'websocket upgrade required');
    }
    if (!originAllowed(req.headers.value('origin'), config.allowedOrigins)) {
      return _text(req, 403, 'origin not allowed');
    }
    final key = parseFeedQuery(req.uri.queryParameters);
    if (key == null) return _text(req, 400, 'bad chatroom');
    final ip = clientIp(
      req.connectionInfo?.remoteAddress.address ?? '?',
      req.headers.value('x-forwarded-for'),
      trustProxy: config.trustProxy,
    );
    switch (_limiter.tryAdmit(ip)) {
      case AdmitResult.perIp:
        return _text(req, 429, 'too many connections');
      case AdmitResult.full:
        return _text(req, 503, 'relay full');
      case AdmitResult.ok:
    }
    final WebSocket ws;
    try {
      ws = await WebSocketTransformer.upgrade(req);
    } on Object {
      _limiter.release(ip);
      return;
    }
    // Detects browsers that vanished without a close.
    ws.pingInterval = const Duration(seconds: 30);
    _sockets.add(ws);
    final client = hub.join(key, (frame) {
      if (ws.readyState == WebSocket.open) ws.add(frame);
    });
    _log('client joined (${_sockets.length} connected)');
    void done() {
      client.leave();
      _limiter.release(ip);
      if (_sockets.remove(ws)) {
        _log('client left (${_sockets.length} connected)');
      }
    }

    ws.listen(
      (data) {
        if (data is! String ||
            data.length > maxFrameBytes ||
            !client.receive(data)) {
          ws.close(WebSocketStatus.policyViolation);
        }
      },
      onDone: done,
      onError: (_) => done(),
      cancelOnError: true,
    );
  }

  Future<void> _static(HttpRequest req) async {
    final root = Directory(config.staticDir!).absolute.path;
    final rel = resolveStatic(
      req.uri.path,
      (r) => File('$root/$r').existsSync(),
    );
    if (rel == null) return _text(req, 404, 'not found');
    final file = File('$root/$rel');
    final res = req.response
      ..headers.contentType = ContentType.parse(contentTypeFor(rel))
      ..headers.set('cache-control', cacheControlFor(rel))
      ..contentLength = await file.length();
    if (req.method == 'HEAD') return res.close();
    await res.addStream(file.openRead());
    await res.close();
  }

  Future<void> _text(HttpRequest req, int status, String body) async {
    final bytes = utf8.encode(body);
    req.response
      ..statusCode = status
      ..headers.contentType = ContentType.text
      ..contentLength = bytes.length
      ..add(bytes);
    await req.response.close();
  }
}
