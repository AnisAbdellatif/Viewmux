import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/repositories/kick_tracker_repository.dart';

final class _Fake implements KickTrackerTransport {
  _Fake(this.answers);
  final Map<String, KickTrackerReply> answers;
  final asked = <String>[];

  @override
  Future<KickTrackerReply> get(String path) async {
    asked.add(path);
    return answers[path] ?? (status: 404, body: null);
  }
}

const _channel = {
  'slug': 'xqc',
  'access': 'full',
  'live': true,
  'timezone': 'Africa/Tunis',
  'tracked_since': '2026-09-24T14:03:59.872874Z',
  'scopes': ['channels', 'live', 'viewers', 'chat'],
};

void main() {
  test('loads every part, parses it, then serves the cache', () async {
    final fake = _Fake({
      'channels/xqc': (status: 200, body: _channel),
      'channels/xqc/streams?period=30d&limit=100': (
        status: 200,
        body: {
          'streams': [
            {
              'id': 1,
              'started_at': '2026-11-30T18:31:03Z',
              'ended_at': null,
              'airtime_s': 3600,
              'category': 'Just Chatting',
              'avg_viewers': 742.5,
              'peak_viewers': 1001,
              'hours_watched': null,
              'excluded': false,
            },
            {'id': 'bad'},
          ],
        },
      ),
      'channels/xqc/viewers?period=7d': (
        status: 200,
        body: {
          't': [1, 2, 3],
          'avg': [10, null],
          'max': [12, null, 5],
          'gaps': [
            [2, 3],
          ],
        },
      ),
      'channels/xqc/heatmap': (
        status: 200,
        body: {
          'values': List.generate(
            7,
            (d) => List.generate(24, (h) => d == 0 ? h : null),
          ),
        },
      ),
    });
    final repo = KickTrackerRepository(fake);
    final stats = await repo.stats('XQC');
    expect(stats.live, isTrue);
    expect(stats.timezone, 'Africa/Tunis');
    expect(stats.streams, hasLength(1));
    final s = stats.streams!.single;
    expect((s.live, s.peakViewers, s.hoursWatched), (true, 1001, null));
    expect(stats.viewers!.avg, [10, null, null]);
    expect(stats.viewers!.gaps, [(2, 3)]);
    expect(stats.heatmap![0][5], 5);
    expect(stats.heatmap![1][5], isNull);

    final before = fake.asked.length;
    expect(identical(await repo.stats('xqc'), stats), isTrue);
    expect(fake.asked.length, before);
  });

  test('a part the key cannot read is left out', () async {
    final fake = _Fake({
      'channels/xqc': (
        status: 200,
        body: {
          ..._channel,
          'scopes': ['channels'],
        },
      ),
      'channels/xqc/streams?period=30d&limit=100': (status: 403, body: null),
    });
    final stats = await KickTrackerRepository(fake).stats('xqc');
    expect((stats.streams, stats.viewers, stats.heatmap), (null, null, null));
    expect(fake.asked, hasLength(2));
  });

  Future<KickTrackerFailure?> failure(KickTrackerTransport t) async {
    try {
      await KickTrackerRepository(t).stats('xqc');
      return null;
    } on KickTrackerException catch (e) {
      return e.failure;
    }
  }

  test('failures are named, and not cached', () async {
    expect(await failure(_Fake({})), KickTrackerFailure.untracked);
    expect(
      await failure(_Fake({'channels/xqc': (status: 403, body: null)})),
      KickTrackerFailure.untracked,
    );
    expect(
      await failure(_Fake({'channels/xqc': (status: 429, body: null)})),
      KickTrackerFailure.busy,
    );
    expect(
      await failure(
        _Fake({
          'channels/xqc': (status: 200, body: {..._channel, 'access': 'live'}),
        }),
      ),
      KickTrackerFailure.liveOnly,
    );
    expect(
      await failure(
        _Fake({
          'channels/xqc': (status: 200, body: _channel),
          'channels/xqc/heatmap': (status: 429, body: null),
        }),
      ),
      KickTrackerFailure.busy,
    );
    expect(
      await failure(_Throws(StateError('x'))),
      KickTrackerFailure.unreachable,
    );
    expect(
      await failure(
        _Throws(const KickTrackerException(KickTrackerFailure.notConfigured)),
      ),
      KickTrackerFailure.notConfigured,
    );

    final flaky = _Fake({});
    final repo = KickTrackerRepository(flaky);
    await expectLater(repo.stats('xqc'), throwsA(isA<KickTrackerException>()));
    flaky.answers['channels/xqc'] = (status: 200, body: _channel);
    expect((await repo.stats('xqc')).live, isTrue);
  });
}

final class _Throws implements KickTrackerTransport {
  _Throws(this.error);
  final Object error;
  @override
  Future<KickTrackerReply> get(String path) async => throw error;
}
