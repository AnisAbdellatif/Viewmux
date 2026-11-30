import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/data/repositories/kick_follows_repository.dart';
import 'package:viewmux/data/services/kick_api_client.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/ui/follows/controllers/followed_channels_controller.dart';
import 'package:viewmux/ui/follows/controllers/kick_follows_controller.dart';

import 'support/fake_preferences_store.dart';

void main() {
  group('KickFollowsController', () {
    late FakePreferencesStore store;
    late ProviderContainer container;
    late KickFollowsController follows;

    List<String> slugs() => [
      for (final follow in container.read(kickFollowsProvider)) follow.slug,
    ];

    setUp(() {
      store = FakePreferencesStore();
      container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(store)],
      );
      follows = container.read(kickFollowsProvider.notifier);
    });
    tearDown(() => container.dispose());

    test('follow appends, lower-cased, and persists', () {
      follows.follow('xQc', name: 'xQc', avatarUrl: 'https://a/x.webp');
      follows.follow('adin');
      expect(slugs(), ['xqc', 'adin']);
      expect(follows.isFollowing('XQC'), isTrue);
      expect(store.values[PreferenceKeys.kickFollows], contains('"xqc"'));
    });

    test('following again keeps the place and takes newer details', () {
      follows.follow('xqc', name: 'old');
      follows.follow('adin');
      follows.follow('XQC', name: 'xQc', avatarUrl: 'https://a/x.webp');
      expect(slugs(), ['xqc', 'adin']);
      final xqc = container.read(kickFollowsProvider).first;
      expect(xqc.name, 'xQc');
      expect(xqc.avatarUrl, 'https://a/x.webp');
    });

    test('a blank slug is not a follow', () {
      follows.follow('  ');
      expect(slugs(), isEmpty);
      expect(store.values, isEmpty);
    });

    test('unfollow removes it, and the last one removes the key', () {
      follows.follow('xqc');
      follows.follow('adin');
      follows.unfollow('XQC');
      expect(slugs(), ['adin']);
      expect(follows.isFollowing('xqc'), isFalse);

      follows.unfollow('adin');
      expect(slugs(), isEmpty);
      expect(store.values, isNot(contains(PreferenceKeys.kickFollows)));
    });

    test('unfollowing something not followed writes nothing', () {
      follows.unfollow('nobody');
      expect(store.values, isEmpty);
    });

    test('remember writes back a new name or picture, and only then', () {
      follows.follow('xqc', name: 'xqc');
      follows.follow('adin', name: 'Adin');
      final before = store.values[PreferenceKeys.kickFollows];

      follows.remember(const [KickChannelStatus(slug: 'adin', name: 'Adin')]);
      expect(
        identical(store.values[PreferenceKeys.kickFollows], before),
        isTrue,
        reason: 'nothing changed, so nothing was written',
      );

      follows.remember(const [
        KickChannelStatus(slug: 'xqc', name: 'xQc', avatarUrl: 'https://p'),
        // Not followed: ignored, not added.
        KickChannelStatus(slug: 'someone', name: 'Someone'),
      ]);
      final after = container.read(kickFollowsProvider);
      expect(after.map((f) => f.slug), ['xqc', 'adin']);
      expect(after.first.name, 'xQc');
      expect(after.first.avatarUrl, 'https://p');
    });
  });

  group('FollowedChannelsController', () {
    late List<String> requested;
    late Map<String, KickChannelStatus Function()> answers;

    ProviderContainer containerWith(List<KickFollow> stored) {
      requested = [];
      answers = {};
      final store = FakePreferencesStore({
        if (stored.isNotEmpty)
          PreferenceKeys.kickFollows: KickFollow.encodeList(stored),
      });
      final repository = KickFollowsRepository(
        fetch: (slug) async {
          requested.add(slug);
          return (answers[slug] ??
              () => throw const KickException('Kick returned HTTP 500.'))();
        },
        // Every poll asks again, so the counts below are requests.
        maxAge: Duration.zero,
      );
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(store),
          kickFollowsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    testWidgets('draws the stored list before Kick answers', (tester) async {
      final container = containerWith([
        KickFollow(slug: 'a', name: 'Stored A'),
        KickFollow(slug: 'b'),
      ]);
      final sub = container.listen(followedChannelsProvider, (_, _) {});

      final first = container.read(followedChannelsProvider);
      expect(first.refreshing, isTrue);
      expect(first.channels.map((c) => c.name), ['Stored A', 'b']);
      expect(first.channels.every((c) => c.isChecking), isTrue);
      expect(requested, isEmpty, reason: 'nothing asked during build');

      sub.close();
      await tester.pump(Duration.zero);
    });

    testWidgets('live first, failures as unknown, names written back', (
      tester,
    ) async {
      final container = containerWith([
        KickFollow(slug: 'a', name: 'Stored A'),
        KickFollow(slug: 'b', name: 'Stored B'),
        KickFollow(slug: 'c', name: 'Stored C'),
      ]);
      answers['a'] = () => const KickChannelStatus(slug: 'a', name: 'A');
      answers['c'] = () => const KickChannelStatus(
        slug: 'c',
        name: 'C',
        live: KickLiveSession(title: 'on air'),
      );
      final sub = container.listen(followedChannelsProvider, (_, _) {});
      await tester.pump(Duration.zero);

      final state = container.read(followedChannelsProvider);
      expect(state.refreshing, isFalse);
      expect(state.channels.map((c) => c.slug), ['c', 'a', 'b']);
      expect(state.live.single.live?.title, 'on air');
      expect(state.channels.last.error, 'Kick returned HTTP 500.');
      expect(state.channels.last.name, 'Stored B');
      expect(state.unreachable, isFalse);

      // Kick's names replace the stored ones; the failed one keeps its own.
      expect(container.read(kickFollowsProvider).map((f) => f.name), [
        'A',
        'Stored B',
        'C',
      ]);
      // And writing them back did not start another round.
      expect(requested, hasLength(3));

      sub.close();
      await tester.pump(Duration.zero);
    });

    testWidgets('every check failing reads as unreachable', (tester) async {
      final container = containerWith([KickFollow(slug: 'a')]);
      final sub = container.listen(followedChannelsProvider, (_, _) {});
      await tester.pump(Duration.zero);
      expect(container.read(followedChannelsProvider).unreachable, isTrue);
      sub.close();
      await tester.pump(Duration.zero);
    });

    testWidgets('polls every minute while watched, never after', (
      tester,
    ) async {
      final container = containerWith([KickFollow(slug: 'a')]);
      answers['a'] = () => const KickChannelStatus(slug: 'a');
      final sub = container.listen(followedChannelsProvider, (_, _) {});

      await tester.pump(Duration.zero);
      expect(requested, hasLength(1), reason: 'the first check');
      await tester.pump(const Duration(seconds: 59));
      expect(requested, hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      expect(requested, hasLength(2));
      await tester.pump(FollowedChannelsController.pollInterval);
      expect(requested, hasLength(3));

      // Nobody watching: autoDispose cancels the timer.
      sub.close();
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(minutes: 10));
      expect(requested, hasLength(3));
      // testWidgets itself also fails on a timer left pending at the end.
    });

    testWidgets('the refresh button asks again at once', (tester) async {
      final container = containerWith([KickFollow(slug: 'a')]);
      answers['a'] = () => const KickChannelStatus(slug: 'a');
      final sub = container.listen(followedChannelsProvider, (_, _) {});
      await tester.pump(Duration.zero);

      await container
          .read(followedChannelsProvider.notifier)
          .refresh(force: true);
      expect(requested, hasLength(2));

      sub.close();
      await tester.pump(Duration.zero);
    });

    testWidgets('unfollowing from the list drops it at once', (tester) async {
      final container = containerWith([
        KickFollow(slug: 'a'),
        KickFollow(slug: 'b'),
      ]);
      answers['a'] = () => const KickChannelStatus(slug: 'a');
      answers['b'] = () => const KickChannelStatus(slug: 'b');
      final sub = container.listen(followedChannelsProvider, (_, _) {});
      await tester.pump(Duration.zero);

      container.read(kickFollowsProvider.notifier).unfollow('a');
      final state = container.read(followedChannelsProvider);
      expect(state.channels.map((c) => c.slug), ['b']);
      // Drawn from the last answer while the new round runs.
      expect(state.channels.single.status, isNotNull);

      sub.close();
      await tester.pump(Duration.zero);
    });

    testWidgets('no follows: nothing to draw, nothing asked', (tester) async {
      final container = containerWith(const []);
      final sub = container.listen(followedChannelsProvider, (_, _) {});
      await tester.pump(const Duration(minutes: 2));
      expect(container.read(followedChannelsProvider).channels, isEmpty);
      expect(requested, isEmpty);
      sub.close();
      await tester.pump(Duration.zero);
    });
  });
}
