import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/data/repositories/kick_follows_repository.dart';
import 'package:viewmux/domain/models/kick_account.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/domain/models/resolved_video.dart';
import 'package:viewmux/ui/auth/controllers/kick_auth_controller.dart';
import 'package:viewmux/ui/home/widgets/kick_home_view.dart';
import 'package:viewmux/ui/player/controllers/video_loader.dart';
import 'package:viewmux/ui/player/widgets/kick_channel_view.dart';

class FakeSignedOutKickAuth extends KickAuthController {
  @override
  Future<KickAccount?> build() async => null;
}

class FakeSignedInKickAuth extends KickAuthController {
  @override
  Future<KickAccount?> build() async {
    return KickAccount(
      sessionToken: 'mock_session_token_123',
      username: 'test_streamer',
      connectedAt: DateTime.now(),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferencesWithCache cache;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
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
    testWidgets('signed out, the follow field adds channels locally', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          kickAuthProvider.overrideWith(FakeSignedOutKickAuth.new),
        ],
      );
      addTearDown(container.dispose);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        buildApp(const KickHomeView(tabId: 1), container),
      );
      await tester.pumpAndSettle();

      final field = find.widgetWithText(
        TextField,
        'Follow a channel: name or kick.com link',
      );
      for (final input in ['https://kick.com/SomeOne', 'someone']) {
        await tester.enterText(field, input);
        await tester.tap(find.widgetWithText(FilledButton, 'Follow'));
        await tester.pump();
      }

      // The second entry is the same channel and must not unfollow it.
      expect(
        container.read(preferencesProvider).kickFollows.map((f) => f.slug),
        ['someone'],
      );
    });

    testWidgets('shows prompt and suggestion chips when kickFollows is empty', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          kickAuthProvider.overrideWith(FakeSignedOutKickAuth.new),
        ],
      );
      addTearDown(container.dispose);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        buildApp(const KickHomeView(tabId: 1), container),
      );
      await tester.pumpAndSettle();

      expect(find.text('Following locally with Viewmux'), findsOneWidget);
      expect(find.text('Connect Kick Account'), findsOneWidget);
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

    testWidgets('shows signed-in account card with session warning badge', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          kickAuthProvider.overrideWith(FakeSignedInKickAuth.new),
        ],
      );
      addTearDown(container.dispose);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        buildApp(const KickHomeView(tabId: 1), container),
      );
      await tester.pumpAndSettle();

      expect(find.text('Connected as @test_streamer'), findsOneWidget);
      expect(
        find.text('Followed channels automatically synced from kick.com.'),
        findsOneWidget,
      );
      expect(find.text('Private Session Active'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(
        find.byTooltip('Using private session token stored in OS keychain.'),
        findsOneWidget,
      );
      expect(find.text('Sync Follows'), findsOneWidget);
      expect(find.text('Disconnect'), findsOneWidget);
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
            kickAuthProvider.overrideWith(FakeSignedOutKickAuth.new),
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

        // Signed out: the sidebar names the list as Viewmux's own.
        expect(find.text('VIEWMUX FOLLOWS'), findsOneWidget);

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
