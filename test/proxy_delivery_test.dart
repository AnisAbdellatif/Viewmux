import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/low_latency_hls_proxy.dart';

/// A throwaway CDN whose answer to each request is up to the test.
Future<HttpServer> _cdn(
  void Function(HttpRequest request, int nth) handler,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final counts = <String, int>{};
  server.listen(
    (r) => handler(r, counts[r.uri.path] = (counts[r.uri.path] ?? 0) + 1),
  );
  addTearDown(() => server.close(force: true));
  return server;
}

Future<(int, List<int>)> _get(Uri uri, {String? range}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
    final response = await request.close();
    final body = <int>[];
    await for (final chunk in response) {
      body.addAll(chunk);
    }
    return (response.statusCode, body);
  } finally {
    client.close(force: true);
  }
}

Future<(int, String)> _text(Uri uri) async {
  final (status, body) = await _get(uri);
  return (status, utf8.decode(body));
}

List<Uri> _segmentsIn(String playlist) => [
  for (final l in playlist.split('\n'))
    if (l.startsWith('http')) Uri.parse(l),
];

void main() {
  late LowLatencyHlsProxy proxy;
  setUp(() => proxy = LowLatencyHlsProxy());
  tearDown(() => proxy.close());

  const vod =
      '#EXTM3U\n#EXT-X-TARGETDURATION:4\n'
      '#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n#EXTINF:4,\nc.ts\n'
      '#EXTINF:4,\nd.ts\n#EXTINF:4,\ne.ts\n#EXT-X-ENDLIST\n';

  group('healing', () {
    test('a playlist that fails once is asked for again', () async {
      final cdn = await _cdn((r, nth) {
        r.response.statusCode = nth == 1 ? 503 : 200;
        if (nth > 1) r.response.write(vod);
        r.response.close();
      });
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/p.m3u8'),
        prefetch: false,
        retainSegments: true,
      );
      expect((await _text(local)).$1, 200);
      expect(proxy.statsFor(local)!.retries, 1);
    });

    test('a refused playlist token is replaced once, then reused', () async {
      final cdn = await _cdn((r, _) {
        r.response.statusCode = r.uri.path == '/old.m3u8' ? 403 : 200;
        if (r.uri.path == '/new.m3u8') r.response.write(vod);
        r.response.close();
      });
      var asked = 0;
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/old.m3u8'),
        prefetch: false,
        retainSegments: true,
        refresh: () async {
          asked++;
          return Uri.parse('http://127.0.0.1:${cdn.port}/new.m3u8');
        },
      );
      expect((await _text(local)).$1, 200);
      expect((await _text(local)).$1, 200);
      expect(asked, 1);
      expect(proxy.statsFor(local)!.refreshes, 1);
    });

    test('a refresh that finds nothing leaves the refusal in place', () async {
      final cdn = await _cdn((r, _) {
        r.response
          ..statusCode = 403
          ..close();
      });
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/old.m3u8'),
        refresh: () async => null,
      );
      expect((await _text(local)).$1, HttpStatus.badGateway);
      expect(proxy.statsFor(local)!.failures, 1);
    });

    test(
      'a segment that fails before its first byte is asked for again',
      () async {
        final cdn = await _cdn((r, nth) {
          if (r.uri.path == '/p.m3u8') {
            r.response.write(vod);
          } else if (r.uri.path == '/a.ts' && nth == 1) {
            r.response.statusCode = 502;
          } else {
            r.response.write('segment');
          }
          r.response.close();
        });
        final local = await proxy.wrap(
          Uri.parse('http://127.0.0.1:${cdn.port}/p.m3u8'),
          prefetch: false,
          retainSegments: true,
        );
        final (_, body) = await _text(local);
        expect(await _text(_segmentsIn(body).first), (200, 'segment'));
        expect(proxy.statsFor(local)!.retries, 1);
      },
    );

    test('a transfer that breaks halfway is continued with a Range', () async {
      final data = List.generate(200000, (i) => i % 251);
      final ranges = <String?>[];
      final cdn = await _cdn((r, nth) async {
        if (r.uri.path == '/p.m3u8') {
          r.response.write(vod);
          await r.response.close();
          return;
        }
        final range = r.headers.value(HttpHeaders.rangeHeader);
        if (r.uri.path != '/a.ts') {
          r.response.write('other');
          await r.response.close();
          return;
        }
        ranges.add(range);
        if (range == null) {
          r.response.contentLength = data.length;
          final socket = await r.response.detachSocket();
          socket.add(data.sublist(0, 80000));
          await socket.flush();
          socket.destroy();
          return;
        }
        final from = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
        r.response
          ..statusCode = HttpStatus.partialContent
          ..contentLength = data.length - from
          ..add(data.sublist(from));
        await r.response.close();
      });
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/p.m3u8'),
        prefetch: false,
        retainSegments: true,
      );
      final (_, body) = await _text(local);
      final (status, got) = await _get(_segmentsIn(body).first);
      expect(status, 200);
      expect(got, data);
      expect(ranges, [null, 'bytes=80000-']);
      expect(proxy.statsFor(local)!.resumes, 1);
    });
  });

  group('read ahead', () {
    test('the next segments arrive without the player asking', () async {
      final reads = <String, int>{};
      final cdn = await _cdn((r, _) {
        if (r.uri.path == '/p.m3u8') {
          r.response.write(vod);
        } else {
          reads[r.uri.path] = (reads[r.uri.path] ?? 0) + 1;
          r.response.write('body ${r.uri.path}');
        }
        r.response.close();
      });
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/p.m3u8'),
        prefetch: false,
        retainSegments: true,
      );
      final segments = _segmentsIn((await _text(local)).$2);
      expect(await _text(segments[0]), (200, 'body /a.ts'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(reads.keys, containsAll(['/b.ts', '/c.ts', '/d.ts']));
      expect(reads.containsKey('/e.ts'), isFalse);
      // Served from memory: the CDN is not asked a second time.
      expect(await _text(segments[1]), (200, 'body /b.ts'));
      expect(reads['/b.ts'], 1);
      expect(proxy.statsFor(local)!.cacheHits, 1);
    });

    test('a segment the player let go of is not fetched twice', () async {
      var reads = 0;
      final cdn = await _cdn((r, _) async {
        if (r.uri.path == '/p.m3u8') {
          r.response.write(vod);
        } else if (r.uri.path == '/a.ts') {
          reads++;
          r.response.contentLength = 8;
          r.response.add([1, 2, 3, 4]);
          await r.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 400));
          r.response.add([5, 6, 7, 8]);
        } else {
          r.response.write('x');
        }
        await r.response.close();
      });
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/p.m3u8'),
        prefetch: false,
        retainSegments: true,
      );
      final first = _segmentsIn((await _text(local)).$2).first;
      // The player asks, then moves on mid-transfer.
      final client = HttpClient();
      final pending = client.getUrl(first).then((q) => q.close());
      await Future<void>.delayed(const Duration(milliseconds: 150));
      client.close(force: true);
      await pending.then((_) {}, onError: (_) {});
      // ...and comes back for the same segment.
      final (status, body) = await _get(first);
      expect(status, 200);
      expect(body, [1, 2, 3, 4, 5, 6, 7, 8]);
      expect(reads, 1);
    });

    test('nothing is fetched ahead under a bandwidth cap', () async {
      final capped = LowLatencyHlsProxy(
        maxBytesPerSecond: () => 50 * 1024 * 1024,
      );
      addTearDown(capped.close);
      final reads = <String>[];
      final cdn = await _cdn((r, _) {
        if (r.uri.path == '/p.m3u8') {
          r.response.write(vod);
        } else {
          reads.add(r.uri.path);
          r.response.write('body');
        }
        r.response.close();
      });
      final local = await capped.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/p.m3u8'),
        prefetch: false,
        retainSegments: true,
      );
      final segments = _segmentsIn((await _text(local)).$2);
      expect(await _text(segments[0]), (200, 'body'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(reads, ['/a.ts']);
    });

    test('a jump elsewhere drops what was being fetched ahead', () async {
      final slow = Completer<void>();
      final reads = <String>[];
      final cdn = await _cdn((r, _) async {
        if (r.uri.path == '/p.m3u8') {
          r.response.write(vod);
        } else {
          reads.add(r.uri.path);
          if (r.uri.path != '/e.ts') await slow.future;
          r.response.write('body');
        }
        await r.response.close();
      });
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/p.m3u8'),
        prefetch: false,
        retainSegments: true,
      );
      final segments = _segmentsIn((await _text(local)).$2);
      unawaited(_get(segments[0]).then((_) {}, onError: (_) {}));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // The player seeks to the last segment while b, c and d are in flight.
      expect(await _text(segments[4]), (200, 'body'));
      slow.complete();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(reads.where((p) => p == '/e.ts'), hasLength(1));
    });
  });

  group('rewind', () {
    test('serves what was recorded, ending nowhere', () async {
      var first = 0;
      final reads = <String, int>{};
      final cdn = await _cdn((r, _) {
        if (r.uri.path == '/live.m3u8') {
          r.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:2\n'
            '#EXT-X-MEDIA-SEQUENCE:$first\n'
            '${[for (var i = first; i < first + 4; i++) '#EXTINF:2.0,\nseg$i.ts\n'].join()}',
          );
        } else {
          reads[r.uri.path] = (reads[r.uri.path] ?? 0) + 1;
          r.response.write('video ${r.uri.path}');
        }
        r.response.close();
      });
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/live.m3u8'),
        prefetch: false,
        rewind: true,
      );
      for (final window in [0, 2]) {
        first = window;
        for (final segment in _segmentsIn((await _text(local)).$2)) {
          await _text(segment);
        }
      }
      // seg0..seg5 are held, two seconds each; the CDN lists only seg2..5.
      expect(
        proxy.statsFor(local)!.rewindAvailable,
        const Duration(seconds: 12),
      );

      final rewound = await proxy.rewind(local, const Duration(seconds: 8));
      expect(rewound, isNotNull);
      final (status, body) = await _text(rewound!);
      expect(status, 200);
      expect(body, contains('#EXT-X-MEDIA-SEQUENCE:2'));
      expect(body, isNot(contains('#EXT-X-ENDLIST')));
      final segments = _segmentsIn(body);
      expect(segments, hasLength(4));
      expect(await _text(segments.first), (200, 'video /seg2.ts'));
      expect(reads['/seg2.ts'], 1);

      // Asking for more than is held gives what is held, back to seg0.
      final all = await proxy.rewind(local, const Duration(minutes: 5));
      final (_, wide) = await _text(all!);
      expect(wide, contains('#EXT-X-MEDIA-SEQUENCE:0'));
      expect(await _text(_segmentsIn(wide).first), (200, 'video /seg0.ts'));
      expect(reads['/seg0.ts'], 1);
    });

    test('is not offered without a buffer, or for too little', () async {
      final cdn = await _cdn((r, _) {
        r.response.write(
          '#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:2.0,\nseg0.ts\n',
        );
        r.response.close();
      });
      final plain = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/live.m3u8'),
        prefetch: false,
      );
      await _text(plain);
      expect(await proxy.rewind(plain, const Duration(seconds: 30)), isNull);
      final buffered = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${cdn.port}/live.m3u8'),
        prefetch: false,
        rewind: true,
      );
      await _text(buffered);
      expect(await proxy.rewind(buffered, const Duration(seconds: 30)), isNull);
    });
  });

  test('delivery stats count what was read and how fast', () async {
    final cdn = await _cdn((r, _) {
      r.response.write(
        r.uri.path == '/p.m3u8'
            ? vod
            : String.fromCharCodes(List.filled(300000, 65)),
      );
      r.response.close();
    });
    final local = await proxy.wrap(
      Uri.parse('http://127.0.0.1:${cdn.port}/p.m3u8'),
      prefetch: false,
      retainSegments: true,
    );
    await _get(_segmentsIn((await _text(local)).$2).first);
    final stats = proxy.statsFor(local)!;
    expect(stats.segments, 1);
    // The segment itself, and whatever was read ahead of the player.
    expect(stats.bytes, greaterThanOrEqualTo(300000));
    expect(stats.firstByte, isNotNull);
    expect(stats.failures, 0);
  });
}
