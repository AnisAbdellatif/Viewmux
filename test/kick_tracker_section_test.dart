import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/repositories/kick_tracker_repository.dart';
import 'package:viewmux/ui/kick/kick_tracker_controller.dart';
import 'package:viewmux/ui/kick/kick_tracker_section.dart';

final class _FakeTransport implements KickTrackerTransport {
  bool isLive = true;

  @override
  Future<KickTrackerReply> get(String path) async {
    if (path == 'channels/xqc') {
      return (
        status: 200,
        body: {
          'slug': 'xqc',
          'access': 'full',
          'live': true,
          'scopes': ['channels', 'live', 'viewers', 'chat'],
        },
      );
    }
    if (path.startsWith('channels/xqc/streams')) {
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      return (
        status: 200,
        body: {
          'from': nowSec - 90 * 86400,
          'to': nowSec,
          'streams': [
            {
              'id': 101,
              'started_at': DateTime.fromMillisecondsSinceEpoch(
                (nowSec - 86400) * 1000,
                isUtc: true,
              ).toIso8601String(),
              'airtime_s': 7200,
              'avg_viewers': 500.0,
              'peak_viewers': 800,
              'hours_watched': 1000.0,
              'messages': 5000,
              'unique_chatters': 250,
              'excluded': false,
            },
            {
              'id': 100,
              'started_at': DateTime.fromMillisecondsSinceEpoch(
                (nowSec - 40 * 86400) * 1000,
                isUtc: true,
              ).toIso8601String(),
              'airtime_s': 7200,
              'avg_viewers': 400.0,
              'peak_viewers': 700,
              'hours_watched': 800.0,
              'messages': 4000,
              'unique_chatters': 200,
              'excluded': false,
            },
          ],
        },
      );
    }
    if (path == 'channels/xqc/now') {
      return (
        status: 200,
        body: isLive
            ? {
                'slug': 'xqc',
                'live': true,
                'stream_id': 7,
                'viewers': 1200,
                'active_chatters': 12,
              }
            : {'slug': 'xqc', 'live': false},
      );
    }
    if (path.startsWith('streams/7?from=')) {
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final m = nowSec ~/ 60 * 60;
      final t = [m - 120, m - 60];
      return (
        status: 200,
        body: {
          'viewers': {
            't': t,
            'avg': [1000.0, 1200.0],
            'max': [1000.0, 1200.0],
            'gaps': <Object>[],
          },
        },
      );
    }
    if (path.startsWith('streams/7/chatters?window=')) {
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final m = nowSec ~/ 60 * 60;
      final t = [m - 120, m - 60];
      final uri = Uri.parse(path);
      final w = int.tryParse(uri.queryParameters['window'] ?? '') ?? 10;
      return (
        status: 200,
        body: {
          'window': w,
          't': t,
          'chatters': [10, 12],
        },
      );
    }
    return (status: 404, body: null);
  }
}

void main() {
  testWidgets('live: shows live chart, legend, and updates on range tap', (
    tester,
  ) async {
    final fake = _FakeTransport()..isLive = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kickTrackerTransportProvider.overrideWithValue(fake),
          kickTrackerEnabledProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: KickTrackerSection(slug: 'xqc')),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Channel stats'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Live now'), findsOneWidget);
    expect(find.text('1,200 viewers'), findsOneWidget);
    expect(find.byType(SegmentedButton<int>), findsOneWidget);

    await tester.tap(find.text('5m'));
    await tester.pump();
    expect(find.textContaining('last 5 minutes'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('offline: shows not live message', (tester) async {
    final fake = _FakeTransport()..isLive = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kickTrackerTransportProvider.overrideWithValue(fake),
          kickTrackerEnabledProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: KickTrackerSection(slug: 'xqc')),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Channel stats'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Not live right now'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('stat cards: shows cards with vs previous, omits null cards', (
    tester,
  ) async {
    final fake = _FakeTransport()..isLive = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kickTrackerTransportProvider.overrideWithValue(fake),
          kickTrackerEnabledProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: KickTrackerSection(slug: 'xqc')),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Channel stats'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Avg unique chatters / stream'), findsOneWidget);
    expect(find.text('vs previous'), findsWidgets);
    expect(find.text('Follower gain'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
