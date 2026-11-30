import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/repositories/kick_tracker_repository.dart';
import 'package:viewmux/ui/kick/kick_tracker_controller.dart';

final class _FakeLiveTransport implements KickTrackerTransport {
  int nowCount = 0;
  bool isLive = true;

  @override
  Future<KickTrackerReply> get(String path) async {
    if (path.endsWith('/now')) {
      nowCount++;
      return (
        status: 200,
        body: isLive
            ? {'slug': 'xqc', 'live': true, 'stream_id': 1}
            : {'slug': 'xqc', 'live': false},
      );
    }
    if (path.contains('/chatters')) {
      return (
        status: 200,
        body: {'window': 10, 't': <int>[], 'chatters': <int>[]},
      );
    }
    if (path.startsWith('streams/')) {
      return (
        status: 200,
        body: {
          'viewers': {'t': <int>[], 'avg': <double>[], 'max': <double>[]},
        },
      );
    }
    return (status: 404, body: null);
  }
}

void main() {
  testWidgets('polls while live, stops timer on dispose', (tester) async {
    final fake = _FakeLiveTransport();
    final overrides = [kickTrackerTransportProvider.overrideWithValue(fake)];

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Consumer(
            builder: (_, ref, _) {
              ref.watch(kickTrackerLiveProvider('xqc'));
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(fake.nowCount, 1);

    await tester.pump(const Duration(minutes: 1));
    expect(fake.nowCount, 2);

    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: const SizedBox()),
    );
    await tester.pump();
    await tester.pump(const Duration(minutes: 3));
    expect(fake.nowCount, 2);
  });

  testWidgets('/now answers offline -> after 3 minutes still 1 request', (
    tester,
  ) async {
    final fake = _FakeLiveTransport()..isLive = false;
    final overrides = [kickTrackerTransportProvider.overrideWithValue(fake)];

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Consumer(
            builder: (_, ref, _) {
              ref.watch(kickTrackerLiveProvider('xqc'));
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(fake.nowCount, 1);

    await tester.pump(const Duration(minutes: 3));
    expect(fake.nowCount, 1);
  });
}
