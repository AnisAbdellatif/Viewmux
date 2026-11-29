import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/repositories/kick_follows_repository.dart';
import 'package:viewmux/data/services/kick_api_client.dart';
import 'package:viewmux/domain/models/kick_follow.dart';

/// Stands in for `KickApiClient.channelStatus`. Each request waits on a
/// completer the test controls, so the test can see how many are in flight
/// at once and finish them in any order.
final class FakeKick {
  final pending = <String, Completer<KickChannelStatus>>{};
  final requested = <String>[];
  int inFlight = 0;
  int maxInFlight = 0;

  /// Slugs answered at once, without waiting on the test.
  final instant = <String, KickChannelStatus>{};

  Future<KickChannelStatus> channelStatus(String slug) async {
    requested.add(slug);
    if (instant[slug] case final status?) return status;
    inFlight++;
    maxInFlight = inFlight > maxInFlight ? inFlight : maxInFlight;
    final completer = pending[slug] = Completer();
    try {
      return await completer.future;
    } finally {
      inFlight--;
    }
  }

  void answer(String slug, {bool live = false}) =>
      pending.remove(slug)!.complete(_status(slug, live: live));

  void fail(String slug, Object error) =>
      pending.remove(slug)!.completeError(error);
}

KickChannelStatus _status(String slug, {bool live = false}) =>
    KickChannelStatus(
      slug: slug,
      name: slug.toUpperCase(),
      live: live ? const KickLiveSession(viewerCount: 10) : null,
    );

List<KickFollow> _follows(Iterable<String> slugs) => [
  for (final slug in slugs) KickFollow(slug: slug, name: 'stored $slug'),
];

/// Lets every pending microtask and zero-length timer run.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'never more than four requests in flight, and every one is made',
    () async {
      final kick = FakeKick();
      final repository = KickFollowsRepository(fetch: kick.channelStatus);
      final slugs = [for (var i = 0; i < 10; i++) 'c$i'];

      final result = repository.statuses(_follows(slugs));
      await _settle();
      expect(kick.inFlight, 4);

      // Answer out of order; a free worker picks up the next channel at once.
      while (kick.pending.isNotEmpty) {
        kick.answer(kick.pending.keys.last);
        await _settle();
        expect(kick.inFlight, lessThanOrEqualTo(4));
      }

      final channels = await result;
      expect(kick.maxInFlight, 4);
      expect(kick.requested.toSet(), slugs.toSet());
      expect(kick.requested, hasLength(10));
      expect(channels.map((c) => c.slug), slugs, reason: 'order is kept');
    },
  );

  test('one channel failing costs that channel, not the list', () async {
    final kick = FakeKick();
    final repository = KickFollowsRepository(fetch: kick.channelStatus);

    final result = repository.statuses(_follows(['a', 'b', 'c']));
    await _settle();
    kick.answer('a', live: true);
    kick.fail('b', const KickException('Kick returned HTTP 500.'));
    kick.answer('c');
    final channels = await result;

    expect(channels[0].isLive, isTrue);
    expect(channels[0].name, 'A');

    // Unknown, not offline, and drawn under the stored name.
    expect(channels[1].status, isNull);
    expect(channels[1].isLive, isFalse);
    expect(channels[1].isChecking, isFalse);
    expect(channels[1].error, 'Kick returned HTTP 500.');
    expect(channels[1].name, 'stored b');

    expect(channels[2].isLive, isFalse);
    expect(channels[2].error, isNull);
  });

  test('an unexpected error is still only that channel', () async {
    final kick = FakeKick();
    final repository = KickFollowsRepository(fetch: kick.channelStatus);

    final result = repository.statuses(_follows(['a', 'b']));
    await _settle();
    kick.fail('a', const FormatException('a Cloudflare page, not JSON'));
    kick.answer('b');
    final channels = await result;

    expect(channels[0].error, 'Could not reach Kick.');
    expect(channels[1].status, isNotNull);
  });

  test('answers are reused briefly, and force asks again', () async {
    var now = DateTime(2026, 10, 10, 12);
    final kick = FakeKick()..instant['a'] = _status('a', live: true);
    final repository = KickFollowsRepository(
      fetch: kick.channelStatus,
      clock: () => now,
    );

    await repository.statuses(_follows(['a']));
    now = now.add(const Duration(seconds: 20));
    final cached = await repository.statuses(_follows(['a']));
    expect(kick.requested, ['a'], reason: 'within maxAge, no request');
    expect(cached.single.isLive, isTrue);

    await repository.statuses(_follows(['a']), force: true);
    expect(kick.requested, ['a', 'a']);

    now = now.add(KickFollowsRepository.defaultMaxAge);
    await repository.statuses(_follows(['a']));
    expect(kick.requested, ['a', 'a', 'a'], reason: 'stale, so asked again');
  });

  test('a failure is not cached, and the last answer survives it', () async {
    final kick = FakeKick();
    final repository = KickFollowsRepository(
      fetch: kick.channelStatus,
      maxAge: Duration.zero,
    );

    var result = repository.statuses(_follows(['a']));
    await _settle();
    kick.answer('a', live: true);
    await result;

    result = repository.statuses(_follows(['a']));
    await _settle();
    kick.fail('a', const KickException('Kick did not answer in time.'));
    final failed = await result;
    expect(failed.single.status, isNull);
    // Still there for drawing the list before the next check.
    expect(repository.lastKnown('a')?.isLive, isTrue);

    repository.retainOnly(const []);
    expect(repository.lastKnown('a'), isNull);
  });

  test('two callers at once share one request per channel', () async {
    final kick = FakeKick();
    final repository = KickFollowsRepository(fetch: kick.channelStatus);

    final first = repository.statuses(_follows(['a']));
    final second = repository.statuses(_follows(['a']));
    await _settle();
    expect(kick.requested, ['a']);
    kick.answer('a');
    expect((await first).single.status, isNotNull);
    expect((await second).single.status, isNotNull);
  });

  test('no follows, no requests', () async {
    final kick = FakeKick();
    final repository = KickFollowsRepository(fetch: kick.channelStatus);
    expect(await repository.statuses(const []), isEmpty);
    expect(kick.requested, isEmpty);
  });

  test('lookup throws what Kick said, and caches a success', () async {
    var calls = 0;
    final repository = KickFollowsRepository(
      fetch: (slug) async {
        calls++;
        if (slug != 'xqc') {
          throw const KickException('There is no Kick channel by that name.');
        }
        return const KickChannelStatus(slug: 'xqc', name: 'xQc');
      },
    );
    await expectLater(
      repository.lookup('nobody'),
      throwsA(isA<KickException>()),
    );
    expect(repository.lastKnown('nobody'), isNull);
    expect((await repository.lookup('xqc')).name, 'xQc');
    final listed = await repository.statuses([KickFollow(slug: 'xqc')]);
    expect(listed.single.status?.name, 'xQc');
    expect(calls, 2, reason: "the list reused lookup's answer");
  });
}
