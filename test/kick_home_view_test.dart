import 'package:flutter/material.dart';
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
import 'package:viewmux/domain/models/resolved_video.dart';
import 'package:viewmux/ui/home/widgets/kick_home_view.dart';
import 'package:viewmux/ui/player/controllers/video_loader.dart';
import 'package:viewmux/ui/player/widgets/kick_channel_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferencesWithCache cache;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    cache = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: PreferenceKeys.all,
      ),
    );
  });

  Widget buildApp(Widget child, ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  group('KickHomeView', () {
    testWidgets('shows prompt and suggestion chips when kickFollows is empty', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(cache)],
      );
      addTearDown(container.dispose);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        buildApp(const KickHomeView(tabId: 1), container),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Sign in to Kick to sync your account, or follow streamers in Viewmux to track their live streams and see preview cards here.',
        ),
        findsOneWidget,
      );
      expect(find.text('xqc'), findsWidgets);
      expect(find.text('trainwreckstv'), findsWidgets);
      expect(find.text('westcol'), findsWidgets);

      // Follow via '+' icon next to suggestion chip
      final followButtons = find.byTooltip('Follow xqc');
      expect(followButtons, findsOneWidget);
      await tester.tap(followButtons);
      await tester.pumpAndSettle();

      expect(
        container
            .read(preferencesProvider)
            .kickFollows
            .any((f) => f.slug == 'xqc'),
        isTrue,
      );
    });

    testWidgets(
      'renders live cards, offline section and sidebar for followed channels',
      (tester) async {
        final mockRepo = KickFollowsRepository(
          fetch: (slug) async {
            if (slug == 'streamer1') {
              return const KickChannelStatus(
                slug: 'streamer1',
                name: 'Streamer One',
                live: KickLiveSession(
                  title: 'Playing Big Game',
                  viewerCount: 12500,
                  category: 'Gaming',
                ),
              );
            }
            return const KickChannelStatus(
              slug: 'streamer2',
              name: 'Streamer Two',
              live: null,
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

        // Add 2 follows
        await container
            .read(preferencesProvider.notifier)
            .toggleKickFollow(
              KickFollow(slug: 'streamer1', name: 'Streamer One'),
            );
        await container
            .read(preferencesProvider.notifier)
            .toggleKickFollow(
              KickFollow(slug: 'streamer2', name: 'Streamer Two'),
            );

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          buildApp(const KickHomeView(tabId: 1), container),
        );
        await tester.pumpAndSettle();

        // Live Streams section
        expect(find.text('Live Streams'), findsOneWidget);
        expect(find.text('LIVE'), findsWidgets);
        expect(find.text('12.5K viewers'), findsOneWidget);
        expect(find.text('Playing Big Game'), findsOneWidget);

        // Offline channels section
        expect(find.text('Offline Channels'), findsOneWidget);
        expect(find.text('Streamer Two'), findsWidgets);
        expect(find.text('Offline'), findsWidgets);

        // Sidebar followed channels
        expect(find.text('FOLLOWED CHANNELS'), findsOneWidget);

        // Tapping live card triggers load on videoLoaderProvider
        expect(
          container.read(videoLoaderProvider(1)),
          const AsyncData<ResolvedVideo?>(null),
        );
        await tester.tap(find.text('Playing Big Game'));
        await tester.pump();

        expect(
          container.read(videoLoaderProvider(1)),
          isNot(const AsyncData<ResolvedVideo?>(null)),
        );
      },
    );
  });

  group('KickChannelView follow button', () {
    testWidgets('toggles follow status between Follow and Following', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(cache)],
      );
      addTearDown(container.dispose);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        buildApp(
          const Center(child: KickFollowButton(channel: 'xqc')),
          container,
        ),
      );
      await tester.pumpAndSettle();

      // Initially not followed -> button text is "Follow"
      final followBtn = find.widgetWithText(FilledButton, 'Follow');
      expect(followBtn, findsOneWidget);
      expect(
        container.read(preferencesProvider.notifier).isKickFollowed('xqc'),
        isFalse,
      );

      // Tap Follow
      await tester.tap(followBtn);
      await tester.pumpAndSettle();

      // Button updates to "Following"
      expect(find.widgetWithText(FilledButton, 'Following'), findsOneWidget);
      expect(
        container.read(preferencesProvider.notifier).isKickFollowed('xqc'),
        isTrue,
      );

      // Tap Following to unfollow
      await tester.tap(find.widgetWithText(FilledButton, 'Following'));
      await tester.pumpAndSettle();

      // Button returns to "Follow"
      expect(find.widgetWithText(FilledButton, 'Follow'), findsOneWidget);
      expect(
        container.read(preferencesProvider.notifier).isKickFollowed('xqc'),
        isFalse,
      );
    });
  });
}
