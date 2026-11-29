import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/data/repositories/kick_follows_repository.dart';
import 'package:viewmux/domain/models/kick_follow.dart';

void main() {
  group('KickFollowsRepository caching', () {
    test('reuses cached result within TTL', () async {
      var fetchCount = 0;
      var currentTime = DateTime(2026, 1, 1, 12, 0, 0);

      final repo = KickFollowsRepository(
        fetch: (slug) async {
          fetchCount++;
          return KickChannelStatus(
            slug: slug,
            name: slug.toUpperCase(),
            live: null,
          );
        },
        maxAge: const Duration(seconds: 30),
        now: () => currentTime,
      );

      final follow = KickFollow(slug: 'streamer1');

      // First check fetches from network
      final first = await repo.check([follow]);
      expect(first.length, 1);
      expect(first[0].slug, 'streamer1');
      expect(fetchCount, 1);
      expect(repo.cached('streamer1')?.slug, 'streamer1');

      // Advance clock by 10s (within 30s TTL)
      currentTime = currentTime.add(const Duration(seconds: 10));

      final second = await repo.check([follow]);
      expect(second.length, 1);
      expect(fetchCount, 1); // No new network call

      // Advance clock past 30s TTL
      currentTime = currentTime.add(
        const Duration(seconds: 25),
      ); // now +35s total
      expect(repo.cached('streamer1'), isNull);

      final third = await repo.check([follow]);
      expect(third.length, 1);
      expect(fetchCount, 2); // Fetched again
    });

    test('force: true bypasses cache', () async {
      var fetchCount = 0;
      final repo = KickFollowsRepository(
        fetch: (slug) async {
          fetchCount++;
          return KickChannelStatus(slug: slug);
        },
      );

      final follow = KickFollow(slug: 'streamer1');
      await repo.check([follow]);
      expect(fetchCount, 1);

      await repo.check([follow], force: true);
      expect(fetchCount, 2);
    });
  });

  group('KickFollowsRepository concurrency', () {
    test('bounds in-flight fetches to specified concurrency', () async {
      var inFlight = 0;
      var maxInFlight = 0;
      final completers = <Completer<KickChannelStatus>>[];

      final repo = KickFollowsRepository(
        fetch: (slug) {
          inFlight++;
          if (inFlight > maxInFlight) {
            maxInFlight = inFlight;
          }
          final completer = Completer<KickChannelStatus>();
          completers.add(completer);
          return completer.future;
        },
        concurrency: 2,
      );

      final follows = [
        KickFollow(slug: 's1'),
        KickFollow(slug: 's2'),
        KickFollow(slug: 's3'),
        KickFollow(slug: 's4'),
      ];

      final future = repo.check(follows);

      // Give event loop a turn to start initial worker tasks
      await Future<void>.delayed(Duration.zero);

      // Max in-flight should not exceed 2
      expect(maxInFlight, 2);
      expect(completers.length, 2);

      // Complete the first two
      inFlight--;
      completers[0].complete(const KickChannelStatus(slug: 's1'));
      inFlight--;
      completers[1].complete(const KickChannelStatus(slug: 's2'));

      // Allow workers to pick up s3 and s4
      await Future<void>.delayed(Duration.zero);

      expect(maxInFlight, 2);
      expect(completers.length, 4);

      // Complete the remaining two
      inFlight--;
      completers[2].complete(const KickChannelStatus(slug: 's3'));
      inFlight--;
      completers[3].complete(const KickChannelStatus(slug: 's4'));

      final results = await future;
      expect(results.map((r) => r.slug).toList(), ['s1', 's2', 's3', 's4']);
    });
  });

  group('KickFollowsRepository error handling', () {
    test(
      'recovers from failed fetch with offline placeholder or cached status',
      () async {
        var fail = true;
        final repo = KickFollowsRepository(
          fetch: (slug) async {
            if (fail) throw Exception('Network timeout');
            return KickChannelStatus(
              slug: slug,
              name: 'StreamerOne',
              live: const KickLiveSession(title: 'Live Now'),
            );
          },
        );

        final follow = KickFollow(slug: 'streamer1', name: 'StreamerOne');

        // 1. Initial fetch fails -> offline status with follow's name
        final firstResults = await repo.check([follow]);
        expect(firstResults.length, 1);
        expect(firstResults[0].slug, 'streamer1');
        expect(firstResults[0].isLive, isFalse);
        expect(firstResults[0].name, 'StreamerOne');

        // 2. Network recovers
        fail = false;
        final secondResults = await repo.check([follow], force: true);
        expect(secondResults[0].isLive, isTrue);
        expect(secondResults[0].live?.title, 'Live Now');

        // 3. Network fails again -> falls back to previous cached status
        fail = true;
        final thirdResults = await repo.check([follow], force: true);
        expect(thirdResults[0].isLive, isTrue); // Reused previous cache
      },
    );

    test('one failing channel does not fail the batch', () async {
      final repo = KickFollowsRepository(
        fetch: (slug) async {
          if (slug == 'bad') throw Exception('404 Not Found');
          return KickChannelStatus(
            slug: slug,
            name: slug.toUpperCase(),
            live: null,
          );
        },
      );

      final results = await repo.check([
        KickFollow(slug: 'good1'),
        KickFollow(slug: 'bad'),
        KickFollow(slug: 'good2'),
      ]);

      expect(results.length, 3);
      expect(results[0].slug, 'good1');
      expect(results[1].slug, 'bad');
      expect(results[1].isLive, isFalse);
      expect(results[2].slug, 'good2');
    });
  });

  group('followedChannelsProvider', () {
    test('fetches statuses for followed channels and refreshes', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final cache = await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(
          allowList: PreferenceKeys.all,
        ),
      );

      var fetchCount = 0;
      final mockRepo = KickFollowsRepository(
        fetch: (slug) async {
          fetchCount++;
          return KickChannelStatus(
            slug: slug,
            name: slug.toUpperCase(),
            live: KickLiveSession(title: 'Stream $fetchCount'),
          );
        },
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          kickFollowsRepositoryProvider.overrideWithValue(mockRepo),
        ],
      );
      addTearDown(container.dispose);

      // Initially empty follows
      final initial = await container.read(followedChannelsProvider.future);
      expect(initial, isEmpty);
      expect(fetchCount, 0);

      // Follow a channel
      await container
          .read(preferencesProvider.notifier)
          .toggleKickFollow(KickFollow(slug: 'streamer1'));

      final afterFollow = await container.read(followedChannelsProvider.future);
      expect(afterFollow.length, 1);
      expect(afterFollow[0].slug, 'streamer1');
      expect(afterFollow[0].live?.title, 'Stream 1');
      expect(fetchCount, 1);

      // Refresh triggers re-fetch
      await container.read(followedChannelsProvider.notifier).refresh();
      final afterRefresh = container.read(followedChannelsProvider).value!;
      expect(afterRefresh.length, 1);
      expect(afterRefresh[0].live?.title, 'Stream 2');
      expect(fetchCount, 2);
    });
  });
}
