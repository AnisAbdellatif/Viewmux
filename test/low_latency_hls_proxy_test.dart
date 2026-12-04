import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/low_latency_hls_proxy.dart';
import 'package:viewmux/domain/models/live_wall_clock.dart';

/// The shape of a Kick (AWS IVS) variant playlist, trimmed: two finished
/// segments, then the two still being encoded as `#EXT-X-PREFETCH`.
const _ivsPlaylist = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:6
#EXT-X-MEDIA-SEQUENCE:644
#EXT-X-PROGRAM-DATE-TIME:2026-10-09T09:41:57.922Z
#EXTINF:4.166,live
https://cdn.example/v1/segment/a.ts?dna=1
#EXT-X-PROGRAM-DATE-TIME:2026-10-09T09:42:02.088Z
#EXTINF:4.167,live
https://cdn.example/v1/segment/b.ts?dna=2
#EXT-X-PREFETCH:https://cdn.example/v1/segment/c.ts?dna=3
#EXT-X-PREFETCH:https://cdn.example/v1/segment/d.ts?dna=4
''';

void main() {
  wallClockTests();
  final base = Uri.parse('https://playlist.example/v1/playlist/x.m3u8');

  test('routes an fMP4 init segment through the mapper too', () {
    const playlist =
        '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:5,\nhttps://cdn.example/a.m4s\n';
    final out = LowLatencyHlsProxy.rewritePrefetch(
      playlist,
      base: Uri.parse('https://cdn.example/dir/p.m3u8'),
      prefetch: false,
      mapSegment: (u, _) =>
          Uri.parse('http://127.0.0.1:1/s/${u.pathSegments.last}'),
    );
    expect(out, contains('#EXT-X-MAP:URI="http://127.0.0.1:1/s/init.mp4"'));
    expect(out, contains('http://127.0.0.1:1/s/a.m4s'));
  });

  group('rewritePrefetch', () {
    test('turns each prefetch into a segment after the finished ones', () {
      final lines = const LineSplitter().convert(
        LowLatencyHlsProxy.rewritePrefetch(_ivsPlaylist, base: base),
      );
      final segments = lines
          .where((l) => l.startsWith('https://cdn.example/'))
          .toList();
      expect(segments, [
        'https://cdn.example/v1/segment/a.ts?dna=1',
        'https://cdn.example/v1/segment/b.ts?dna=2',
        'https://cdn.example/v1/segment/c.ts?dna=3',
        'https://cdn.example/v1/segment/d.ts?dna=4',
      ]);
      expect(lines.where((l) => l.startsWith('#EXT-X-PREFETCH')), isEmpty);
    });

    test('gives a prefetched segment the last finished duration', () {
      final lines = const LineSplitter().convert(
        LowLatencyHlsProxy.rewritePrefetch(_ivsPlaylist, base: base),
      );
      final c = lines.indexOf('https://cdn.example/v1/segment/c.ts?dna=3');
      expect(lines[c - 1], '#EXTINF:4.167,live');
    });

    test('keeps the media sequence, so numbering survives reloads', () {
      expect(
        LowLatencyHlsProxy.rewritePrefetch(_ivsPlaylist, base: base),
        contains('#EXT-X-MEDIA-SEQUENCE:644'),
      );
    });

    test('makes relative segment URIs absolute against the upstream', () {
      const relative = '''
#EXTM3U
#EXTINF:2.000,live
seg/1.ts
#EXT-X-PREFETCH:seg/2.ts
''';
      final out = LowLatencyHlsProxy.rewritePrefetch(relative, base: base);
      expect(out, contains('https://playlist.example/v1/playlist/seg/1.ts'));
      expect(out, contains('https://playlist.example/v1/playlist/seg/2.ts'));
    });

    test('a prefetch discontinuity becomes a discontinuity', () {
      const broken = '''
#EXTM3U
#EXTINF:2.000,live
https://cdn.example/1.ts
#EXT-X-PREFETCH-DISCONTINUITY
#EXT-X-PREFETCH:https://cdn.example/2.ts
''';
      final out = LowLatencyHlsProxy.rewritePrefetch(broken, base: base);
      expect(out, contains('#EXT-X-DISCONTINUITY\n'));
      expect(out, isNot(contains('PREFETCH')));
    });
  });

  group('proxy', () {
    late HttpServer upstream;
    late LowLatencyHlsProxy proxy;

    setUp(() async {
      upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) {
        request.response
          ..write(_ivsPlaylist)
          ..close();
      });
      proxy = LowLatencyHlsProxy();
    });

    tearDown(() async {
      await proxy.close();
      await upstream.close(force: true);
    });

    Future<(int, String)> get(Uri uri) async {
      final client = HttpClient();
      try {
        final response = await (await client.getUrl(uri)).close();
        return (
          response.statusCode,
          await response.transform(utf8.decoder).join(),
        );
      } finally {
        client.close(force: true);
      }
    }

    test('serves a registered playlist rewritten, from loopback', () async {
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${upstream.port}/variant.m3u8'),
      );
      expect(local.host, '127.0.0.1');

      final (status, body) = await get(local);
      expect(status, HttpStatus.ok);
      expect(body, contains('https://cdn.example/v1/segment/d.ts?dna=4'));
      expect(body, isNot(contains('#EXT-X-PREFETCH')));
    });

    test(
      'without a cap segments stay direct; with one they come back paced',
      () async {
        final segment = List.filled(100000, 7);
        final cdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        cdn.listen((request) {
          request.response
            ..add(segment)
            ..close();
        });
        addTearDown(() => cdn.close(force: true));
        final playlist =
            '#EXTM3U\n#EXTINF:2.0,\nhttp://127.0.0.1:${cdn.port}/a.ts\n';
        final lists = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => lists.close(force: true));
        lists.listen(
          (r) => r.response
            ..write(playlist)
            ..close(),
        );
        // 100 KB at 200 KB/s: must take about half a second.
        final capped = LowLatencyHlsProxy(maxBytesPerSecond: () => 200000);
        addTearDown(capped.close);
        final local = await capped.wrap(
          Uri.parse('http://127.0.0.1:${lists.port}/v.m3u8'),
        );
        final (_, body) = await get(local);
        final segUrl = Uri.parse(body.trim().split('\n').last);
        expect(segUrl.path, startsWith('/s/'));

        final clock = Stopwatch()..start();
        final client = HttpClient();
        final res = await (await client.getUrl(segUrl)).close();
        final bytes = await res.fold<int>(0, (n, c) => n + c.length);
        client.close(force: true);
        expect(bytes, 100000);
        expect(clock.elapsedMilliseconds, greaterThan(400));
      },
    );

    test(
      'passes a file through with its range, paced across requests',
      () async {
        final body = List.generate(100000, (i) => i % 251);
        final cdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        cdn.listen((request) {
          final range = request.headers.value(HttpHeaders.rangeHeader);
          final start = range == null
              ? 0
              : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
          request.response
            ..statusCode = range == null ? 200 : HttpStatus.partialContent
            ..headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes $start-99999/100000',
            )
            ..add(body.sublist(start))
            ..close();
        });
        addTearDown(() => cdn.close(force: true));
        // 200 KB/s shared: two 100 KB reads must take about a second together.
        final capped = LowLatencyHlsProxy(maxBytesPerSecond: () => 200000);
        addTearDown(capped.close);
        final local = await capped.wrapFile(
          Uri.parse('http://127.0.0.1:${cdn.port}/videoplayback'),
        );
        expect(local.path, isNot(contains('.')));

        Future<(int, List<int>, String?)> read(String? range) async {
          final client = HttpClient();
          final req = await client.getUrl(local);
          if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
          final res = await req.close();
          final bytes = await res.fold<List<int>>([], (a, c) => a..addAll(c));
          client.close(force: true);
          return (
            res.statusCode,
            bytes,
            res.headers.value(HttpHeaders.contentRangeHeader),
          );
        }

        final clock = Stopwatch()..start();
        final both = await Future.wait([read(null), read(null)]);
        expect(both.every((r) => r.$2.length == 100000), isTrue);
        expect(clock.elapsedMilliseconds, greaterThan(850));

        final (status, tail, contentRange) = await read('bytes=99000-');
        expect(status, HttpStatus.partialContent);
        expect(tail, body.sublist(99000));
        expect(contentRange, 'bytes 99000-99999/100000');
      },
    );

    test(
      'reuses complete VOD segments until they leave the playhead window',
      () async {
        var reads = 0;
        final cdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => cdn.close(force: true));
        cdn.listen((r) {
          final body = r.uri.path.endsWith('.m3u8')
              ? '#EXTM3U\n#EXTINF:4,\na.ts\n#EXT-X-ENDLIST\n'
              : 'fetch ${++reads}';
          r.response
            ..write(body)
            ..close();
        });
        final playlist = await proxy.wrap(
          Uri.parse('http://127.0.0.1:${cdn.port}/vod.m3u8'),
          prefetch: false,
          retainSegments: true,
        );
        final (_, body) = await get(playlist);
        final segment = Uri.parse(
          body.split('\n').singleWhere((s) => s.startsWith('http')),
        );
        expect(await get(segment), (200, 'fetch 1'));
        proxy.updatePlayhead(playlist, const Duration(seconds: 33));
        expect(await get(segment), (200, 'fetch 1'));
        proxy.updatePlayhead(playlist, const Duration(seconds: 34));
        expect(await get(segment), (200, 'fetch 2'));
      },
    );

    test('refuses anything it was not asked to serve', () async {
      final local = await proxy.wrap(
        Uri.parse('http://127.0.0.1:${upstream.port}/variant.m3u8'),
      );
      final (status, _) = await get(local.replace(path: '/not-a-token.m3u8'));
      expect(status, HttpStatus.notFound);
    });
  });
}

// A trimmed real Kick playlist (2026-12-01): PDT on every finished segment, the
// server's clock in the playlist-creation DATERANGE, two prefetched segments.
const _ivs = '''
#EXTM3U
#EXT-X-DATERANGE:ID="playlist-creation-1",CLASS="timestamp",START-DATE="2026-12-01T23:58:48.103Z",X-SERVER-TIME="1796169528.10"
#EXT-X-PROGRAM-DATE-TIME:2026-12-01T23:58:41.945Z
#EXTINF:2.000,live
a.ts
#EXT-X-PROGRAM-DATE-TIME:2026-12-01T23:58:43.945Z
#EXTINF:2.000,live
b.ts
#EXT-X-PREFETCH:c.ts
#EXT-X-PREFETCH:d.ts
''';

void wallClockTests() {
  group('LiveWallClock', () {
    final base = Uri.parse('https://cdn.example/p.m3u8');
    test('prefetched entries continue from the last tagged segment', () {
      final t = LowLatencyHlsProxy.parseTimeline(
        LowLatencyHlsProxy.rewritePrefetch(_ivs, base: base),
      );
      expect(t.starts.length, 4);
      expect(t.starts[2], DateTime.utc(2026, 12, 1, 23, 58, 45, 945));
      expect(t.serverTime, DateTime.utc(2026, 12, 1, 23, 58, 48, 100));
    });

    test('latency is now minus the anchor plus position, skew removed', () {
      final t = LowLatencyHlsProxy.parseTimeline(
        LowLatencyHlsProxy.rewritePrefetch(_ivs, base: base),
      );
      final clock = LiveWallClock();
      // The local clock runs 5 s fast; the server clock corrects it.
      clock.observe(
        starts: t.starts,
        startIndex: -2,
        serverTime: t.serverTime,
        fetchedAt: DateTime.utc(2026, 12, 1, 23, 58, 53, 100),
      );
      // Origin is 23:58:45.945; 3 s of playback in, the local clock reads
      // 23:58:56.945 (= 51.945 server time): 51.945 - 48.945 = 3 s behind.
      final lag = clock.latency(
        const Duration(seconds: 3),
        now: DateTime.utc(2026, 12, 1, 23, 58, 56, 945),
      );
      expect(lag, const Duration(seconds: 3));
      // The same stale server time on a later reload must not move the offset.
      clock.observe(
        starts: t.starts,
        startIndex: -2,
        serverTime: t.serverTime,
        fetchedAt: DateTime.utc(2026, 12, 1, 23, 59, 3, 100),
      );
      expect(
        clock.latency(
          const Duration(seconds: 3),
          now: DateTime.utc(2026, 12, 1, 23, 58, 56, 945),
        ),
        lag,
      );
      clock.restart();
      expect(clock.latency(Duration.zero), isNull);
    });
  });
}
