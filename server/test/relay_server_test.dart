import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:viewmux_relay/relay_server.dart';
import 'package:viewmux_relay/tracker_proxy.dart';

void main() {
  group('originAllowed', () {
    test('default allows only localhost dev origins', () {
      for (final o in [
        'http://localhost:8080',
        'http://127.0.0.1:5000',
        'http://localhost',
      ]) {
        expect(originAllowed(o, null), isTrue, reason: o);
      }
      for (final o in [
        'https://localhost:8080',
        'http://localhost.evil.com',
        'http://evil.com/localhost:1',
        'http://127.0.0.1.evil.com',
      ]) {
        expect(originAllowed(o, null), isFalse, reason: o);
      }
      expect(originAllowed(null, null), isFalse);
    });

    test('a list means exact matches only', () {
      const list = ['https://viewmux.example'];
      expect(originAllowed('https://viewmux.example', list), isTrue);
      expect(originAllowed('https://viewmux.example:8443', list), isFalse);
      expect(originAllowed('http://localhost:1', list), isFalse);
    });
  });

  test('parseSlug', () {
    expect(parseSlug('XQC'), 'xqc');
    expect(parseSlug('a_b-9'), 'a_b-9');
    for (final bad in ['', 'a b', 'a/b', '..', 'a.b', 'x' * 41, 'é']) {
      expect(parseSlug(bad), isNull, reason: bad);
    }
  });

  test('masterUrlAllowed is https on live-video.net only', () {
    bool ok(String u) => masterUrlAllowed(Uri.parse(u));
    expect(ok('https://x.playback.live-video.net/a.m3u8?token=t'), isTrue);
    expect(ok('http://x.playback.live-video.net/a.m3u8'), isFalse);
    expect(ok('https://live-video.net.evil.com/a'), isFalse);
    expect(ok('https://evillive-video.net/a'), isFalse);
    expect(ok('https://127.0.0.1/a'), isFalse);
  });

  group('planChannel', () {
    const pb = 'https://a.playback.live-video.net/m.m3u8?token=t';
    String json(Object? ls, Object? p) =>
        jsonEncode({'livestream': ls, 'playback_url': p});
    test('live', () {
      final p = planChannel(200, json({'id': 1}, pb));
      expect(p, isA<PlayAt>());
    });
    test('offline and unknown', () {
      expect((planChannel(200, json(null, pb)) as Refuse).body, 'offline');
      expect((planChannel(200, json({}, null)) as Refuse).status, 404);
      expect((planChannel(404, '') as Refuse).body, 'unknown channel');
    });
    test('upstream trouble is 502', () {
      expect((planChannel(403, '') as Refuse).status, 502);
      expect((planChannel(200, 'nope') as Refuse).status, 502);
      expect((planChannel(200, '[]') as Refuse).status, 502);
      final bad = planChannel(200, json({}, 'https://evil.com/m.m3u8'));
      expect((bad as Refuse).status, 502);
    });
  });

  group('HlsResolver', () {
    const pb = 'https://a.playback.live-video.net/m.m3u8?token=t';
    final live = jsonEncode({'livestream': {}, 'playback_url': pb});
    test('caches 5 s and coalesces concurrent calls', () async {
      var now = DateTime(2026);
      final gate = Completer<void>();
      final urls = <Uri>[];
      final r = HlsResolver((u, _) async {
        urls.add(u);
        await gate.future;
        return u.host == 'kick.com'
            ? (status: 200, body: live)
            : (status: 200, body: '#EXTM3U');
      }, now: () => now);
      final a = r.resolve('xqc');
      final b = r.resolve('xqc');
      gate.complete();
      expect((await a).body, '#EXTM3U');
      expect((await b).status, 200);
      expect(urls.length, 2);
      now = now.add(const Duration(seconds: 4));
      await r.resolve('xqc');
      expect(urls.length, 2);
      now = now.add(const Duration(seconds: 2));
      await r.resolve('xqc');
      expect(urls.length, 4);
    });
    test('fetch errors and bad playlist status map to 502', () async {
      final logs = <String>[];
      final boom = HlsResolver(
        (_, _) async => throw const SocketException('x'),
        log: logs.add,
      );
      expect((await boom.resolve('a')).status, 502);
      expect(logs.join(), isNot(contains('token')));
      final bad = HlsResolver(
        (u, _) async => u.host == 'kick.com'
            ? (status: 200, body: live)
            : (status: 403, body: ''),
      );
      expect((await bad.resolve('a')).status, 502);
    });
    test('offline is 404', () async {
      final r = HlsResolver(
        (_, _) async => (status: 200, body: '{"livestream":null}'),
      );
      expect((await r.resolve('a')).body, 'offline');
    });
  });

  test('RateLimiter: per address, per minute window', () {
    var now = DateTime(2026);
    final l = RateLimiter(2, now: () => now);
    expect(l.allow('a'), isTrue);
    expect(l.allow('a'), isTrue);
    expect(l.allow('a'), isFalse);
    expect(l.allow('b'), isTrue);
    now = now.add(const Duration(minutes: 1));
    expect(l.allow('a'), isTrue);
  });

  group('GET /hls over HTTP', () {
    late RelayServer server;
    late HttpClient http;
    const pb = 'https://a.playback.live-video.net/m.m3u8?token=t';
    setUp(() async {
      server = RelayServer(
        const RelayConfig(host: '127.0.0.1', port: 0, hlsRatePerMin: 3),
        fetch: (u, _) async => u.host == 'kick.com'
            ? u.path.endsWith('/gone')
                  ? (status: 404, body: '')
                  : (
                      status: 200,
                      body: jsonEncode({'livestream': {}, 'playback_url': pb}),
                    )
            : (status: 200, body: '#EXTM3U\n'),
        log: (_) {},
      );
      await server.start();
      http = HttpClient();
    });
    tearDown(() async {
      http.close(force: true);
      await server.stop();
    });

    Future<(HttpClientResponse, String)> call(
      String method,
      String path, {
      String? origin,
    }) async {
      final req = await http.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${server.port}$path'),
      );
      if (origin != null) req.headers.set('origin', origin);
      final res = await req.close();
      return (res, await utf8.decodeStream(res));
    }

    test('same-origin: playlist, no CORS headers', () async {
      final (res, body) = await call('GET', '/hls/XQC.m3u8');
      expect(res.statusCode, 200);
      expect(body, '#EXTM3U\n');
      expect(
        res.headers.contentType?.mimeType,
        'application/vnd.apple.mpegurl',
      );
      expect(res.headers.value('cache-control'), 'no-store');
      expect(res.headers.value('access-control-allow-origin'), isNull);
    });

    test('allowed origin is echoed; others get 403; preflight 204', () async {
      const o = 'http://localhost:8080';
      final (res, _) = await call('GET', '/hls/xqc.m3u8', origin: o);
      expect(res.headers.value('access-control-allow-origin'), o);
      expect(res.headers.value('vary'), 'Origin');
      final (bad, _) = await call(
        'GET',
        '/hls/xqc.m3u8',
        origin: 'https://evil.com',
      );
      expect(bad.statusCode, 403);
      final (pre, _) = await call('OPTIONS', '/hls/xqc.m3u8', origin: o);
      expect(pre.statusCode, 204);
      expect(pre.headers.value('access-control-allow-methods'), 'GET');
      expect(pre.headers.value('access-control-allow-origin'), o);
    });

    test('bad slug 404, unknown channel 404, rate limit 429', () async {
      expect((await call('GET', '/hls/a.b.m3u8')).$1.statusCode, 404);
      final (gone, body) = await call('GET', '/hls/gone.m3u8');
      expect((gone.statusCode, body), (404, 'unknown channel'));
      await call('GET', '/hls/xqc.m3u8');
      expect((await call('GET', '/hls/xqc.m3u8')).$1.statusCode, 429);
    });
  });

  test('trackerUpstream allow-lists paths and rebuilds the query', () {
    expect(trackerUpstream('channels/XQC', {}), 'channels/xqc');
    expect(
      trackerUpstream('channels/xqc/streams', {
        'period': '90d',
        'limit': '500',
        'evil': '1',
      }),
      'channels/xqc/streams?period=90d&limit=500',
    );
    expect(
      trackerUpstream('channels/xqc/streams', {'limit': '501'}),
      'channels/xqc/streams',
    );
    expect(
      trackerUpstream('channels/xqc/viewers', {'period': '7d', 'limit': '9'}),
      isNull,
    );
    expect(
      trackerUpstream('channels/xqc/heatmap', {'period': '7d'}),
      isNull,
    );
    expect(
      trackerUpstream('channels/xqc/streams', {'period': 'all', 'limit': '0'}),
      'channels/xqc/streams',
    );
    expect(
      trackerUpstream('channels/XQC/now', {'from': '1', 'period': '7d'}),
      'channels/xqc/now',
    );
    expect(
      trackerUpstream('streams/42', {'from': '1796040900', 'x': 'y'}),
      'streams/42?from=1796040900',
    );
    expect(
      trackerUpstream('streams/42/chatters', {'window': '10', 'from': '5'}),
      'streams/42/chatters?window=10&from=5',
    );
    expect(
      trackerUpstream('streams/42/chatters', {'window': '7', 'from': '-1'}),
      'streams/42/chatters',
    );
    for (final bad in [
      'channels',
      'channels/a.b',
      'channels/xqc/chat-log/messages',
      'channels/xqc/followers',
      'streams/abc',
      'streams/42/markers',
      'streams/1234567890123',
      'channels/xqc/now/x',
      'live',
      '../admin',
    ]) {
      expect(trackerUpstream(bad, {}), isNull, reason: bad);
    }
  });

  group('GET /tracker over HTTP', () {
    late HttpClient http;
    final asked = <Uri>[];

    Future<RelayServer> serve(String key) async {
      final server = RelayServer(
        RelayConfig(host: '127.0.0.1', port: 0, trackerKey: key),
        trackerFetch: (u, k) async {
          asked.add(u);
          expect(k, key);
          return u.path.endsWith('/gone')
              ? (status: 404, body: '{"error":{"code":"not_found"}}')
              : u.path.endsWith('/broken')
              ? (status: 401, body: '{"error":{"code":"invalid_key"}}')
              : (status: 200, body: '{"slug":"xqc"}');
        },
        log: (_) {},
      );
      await server.start();
      return server;
    }

    setUp(() {
      asked.clear();
      http = HttpClient();
    });
    tearDown(() => http.close(force: true));

    Future<(int, String)> get(RelayServer server, String path) async {
      final req = await http.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}$path'),
      );
      final res = await req.close();
      return (res.statusCode, await utf8.decodeStream(res));
    }

    test('forwards with the key, caches, maps errors', () async {
      final server = await serve('k');
      addTearDown(server.stop);
      expect(await get(server, '/tracker/channels/XQC'), (
        200,
        '{"slug":"xqc"}',
      ));
      await get(server, '/tracker/channels/xqc');
      expect(asked, [
        Uri.parse('https://kicktracker.anisabdellatif.me/api/v1/channels/xqc'),
      ]);
      expect((await get(server, '/tracker/channels/gone')).$1, 404);
      expect((await get(server, '/tracker/channels/broken')).$1, 502);
      expect((await get(server, '/tracker/streams/x')).$1, 404);
    });

    test('no key: 503 and nothing asked', () async {
      final server = await serve('');
      addTearDown(server.stop);
      expect((await get(server, '/tracker/channels/xqc')).$1, 503);
      expect(asked, isEmpty);
    });
  });

  test('clientIp counts hops from the right', () {
    expect(
      clientIp('10.0.0.1', '1.2.3.4, 172.18.0.2', trustProxy: true, hops: 2),
      '1.2.3.4',
    );
    expect(
      clientIp('10.0.0.1', '1.2.3.4', trustProxy: true, hops: 2),
      '1.2.3.4',
    );
  });

  test('clientIp honours X-Forwarded-For only when trusted', () {
    expect(clientIp('10.0.0.1', '1.2.3.4', trustProxy: false), '10.0.0.1');
    expect(
      clientIp('10.0.0.1', '9.9.9.9, 1.2.3.4', trustProxy: true),
      '1.2.3.4',
    );
    expect(clientIp('10.0.0.1', null, trustProxy: true), '10.0.0.1');
  });

  group('resolveStatic', () {
    bool isFile(String r) =>
        {'index.html', 'main.dart.js', 'a/b.css'}.contains(r);
    test('serves files and the root', () {
      expect(resolveStatic('/', isFile), 'index.html');
      expect(resolveStatic('/main.dart.js', isFile), 'main.dart.js');
      expect(resolveStatic('/a/b.css', isFile), 'a/b.css');
    });
    test('SPA fallback only for extensionless paths', () {
      expect(resolveStatic('/xqc', isFile), 'index.html');
      expect(resolveStatic('/missing.js', isFile), isNull);
    });
    test('traversal is refused', () {
      for (final p in [
        '/../etc/passwd',
        '/a/../../x',
        '/%2e%2e/secret',
        '/%2e%2e%2fsecret',
        r'/..\x',
        '/a%00',
        '/%zz',
      ]) {
        expect(resolveStatic(p, (_) => true), isNull, reason: p);
      }
    });
  });

  test('content type and cache headers', () {
    expect(contentTypeFor('x/y.wasm'), 'application/wasm');
    expect(contentTypeFor('a.MJS'), startsWith('text/javascript'));
    expect(contentTypeFor('noext'), 'application/octet-stream');
    expect(cacheControlFor('index.html'), 'no-cache');
    expect(cacheControlFor('flutter_service_worker.js'), 'no-cache');
    expect(cacheControlFor('main.dart.wasm'), 'no-cache');
    expect(
      cacheControlFor('ivs/1.56.2/amazon-ivs-player.min.js'),
      contains('immutable'),
    );
    final t = DateTime.utc(2026);
    expect(etagFor(t, 10), etagFor(t, 10));
    expect(etagFor(t, 10), isNot(etagFor(t, 11)));
    expect(
      etagFor(t, 10),
      isNot(etagFor(t.add(const Duration(seconds: 1)), 10)),
    );
  });
}
