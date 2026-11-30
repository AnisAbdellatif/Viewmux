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
      'channels/xqc/streams?period=90d&limit=500': (
        status: 200,
        body: {
          'from': 1700000000,
          'to': 1707777777,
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
              'follower_gain': 15,
              'excluded': false,
            },
            {'id': 'bad'},
          ],
        },
      ),
    });
    final repo = KickTrackerRepository(fake);
    final stats = await repo.stats('XQC');
    expect(stats.live, isTrue);
    expect(stats.streamsFrom, 1700000000);
    expect(stats.streamsTo, 1707777777);
    expect(stats.streams, hasLength(1));
    final s = stats.streams!.single;
    expect(
      (s.live, s.peakViewers, s.hoursWatched, s.followerGain),
      (true, 1001, null, 15),
    );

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
      'channels/xqc/streams?period=90d&limit=500': (status: 403, body: null),
    });
    final stats = await KickTrackerRepository(fake).stats('xqc');
    expect(stats.streams, isNull);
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
          'channels/xqc/streams?period=90d&limit=500': (
            status: 429,
            body: null,
          ),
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

  group('live', () {
    final now = DateTime.utc(2026, 11, 30, 12, 30, 40);
    final from =
        DateTime.utc(2026, 11, 30, 12, 15).millisecondsSinceEpoch ~/ 1000;

    test('offline: /now -> live == false, only one request asked', () async {
      final fake = _Fake({
        'channels/xqc/now': (status: 200, body: {'slug': 'xqc', 'live': false}),
      });
      final repo = KickTrackerRepository(fake);
      final res = await repo.live('XQC', now: now);
      expect(res.live, isFalse);
      expect(fake.asked, ['channels/xqc/now']);
    });

    test('live: loads stream and aligns chatters across windows', () async {
      final fake = _Fake({
        'channels/xqc/now': (
          status: 200,
          body: {
            'slug': 'xqc',
            'live': true,
            'stream_id': 7,
            'viewers': 1200,
            'active_chatters': 40,
          },
        ),
        'streams/7?from=$from': (
          status: 200,
          body: {
            'viewers': {
              't': [from + 60, from + 120, from + 180],
              'avg': [1000, null, 1200],
              'max': [1000, null, 1200],
              'gaps': <Object>[],
            },
          },
        ),
        'streams/7/chatters?window=5&from=$from': (
          status: 200,
          body: {
            'window': 5,
            't': [from + 60, from + 120],
            'chatters': [10, 12],
          },
        ),
        'streams/7/chatters?window=10&from=$from': (status: 403, body: null),
        'streams/7/chatters?window=15&from=$from': (
          status: 200,
          body: {
            'window': 15,
            't': [from + 60, from + 120, from + 180],
            'chatters': [30, null, 33],
          },
        ),
      });
      final repo = KickTrackerRepository(fake);
      final res = await repo.live('xqc', now: now);
      expect(res.live, isTrue);
      expect(res.viewersNow, 1200);
      expect(res.chattersNow, 40);
      expect(res.viewers!.avg, [1000.0, null, 1200.0]);
      expect(res.chatters.keys.toSet(), {5, 15});
      expect(res.chatters[5], [10, 12, 12]);
      expect(res.chatters[15], [30, null, 33]);
      expect(
        fake.asked,
        containsAll([
          'streams/7?from=$from',
          'streams/7/chatters?window=5&from=$from',
          'streams/7/chatters?window=10&from=$from',
          'streams/7/chatters?window=15&from=$from',
        ]),
      );
    });

    test(
      'no stream_id throws KickTrackerException with failure liveOnly',
      () async {
        final fake = _Fake({
          'channels/xqc/now': (
            status: 200,
            body: {'slug': 'xqc', 'live': true},
          ),
        });
        final repo = KickTrackerRepository(fake);
        expect(
          repo.live('xqc', now: now),
          throwsA(
            isA<KickTrackerException>().having(
              (e) => e.failure,
              'failure',
              KickTrackerFailure.liveOnly,
            ),
          ),
        );
      },
    );

    test('/now 404 -> untracked; stream 429 -> busy', () async {
      final untracked = KickTrackerRepository(_Fake({}));
      expect(
        untracked.live('xqc', now: now),
        throwsA(
          isA<KickTrackerException>().having(
            (e) => e.failure,
            'failure',
            KickTrackerFailure.untracked,
          ),
        ),
      );

      final busy = KickTrackerRepository(
        _Fake({
          'channels/xqc/now': (
            status: 200,
            body: {'slug': 'xqc', 'live': true, 'stream_id': 7},
          ),
          'streams/7?from=$from': (status: 429, body: null),
        }),
      );
      expect(
        busy.live('xqc', now: now),
        throwsA(
          isA<KickTrackerException>().having(
            (e) => e.failure,
            'failure',
            KickTrackerFailure.busy,
          ),
        ),
      );
    });
  });
}

final class _Throws implements KickTrackerTransport {
  _Throws(this.error);
  final Object error;
  @override
  Future<KickTrackerReply> get(String path) async => throw error;
}
