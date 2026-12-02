import 'package:material_ui/material_ui.dart';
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
import 'package:viewmux/data/services/kick_session_service.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/ui/auth/widgets/kick_session_warning_dialog.dart';

class FakeKickSessionService extends Fake implements KickSessionService {
  bool openKickSignInCalled = false;
  String? storedToken;

  @override
  Future<void> openKickSignIn() async {
    openKickSignInCalled = true;
  }

  @override
  Future<String?> getStoredSession() async => storedToken;

  @override
  Future<void> saveSession(String token) async {
    storedToken = token;
  }

  @override
  Future<void> clearSession() async {
    storedToken = null;
  }

  @override
  Future<String?> extractSessionToken() async => 'browser_extracted_token_123';

  @override
  Future<({String? username, String? avatarUrl, String? channelSlug})>
  fetchProfile(String sessionToken) async =>
      (username: 'streamer_abc', avatarUrl: null, channelSlug: null);

  @override
  Future<void> closeKickSignIn() async {}

  @override
  Future<List<KickFollow>> fetchFollowedChannels(String sessionToken) async {
    return [KickFollow(slug: 'streamer_abc', name: 'Streamer ABC')];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferencesWithCache cache;
  late FakeKickSessionService fakeService;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    cache = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: PreferenceKeys.all,
      ),
    );
    fakeService = FakeKickSessionService();
  });

  Widget buildApp(Widget child, ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  group('KickSessionWarningDialog', () {
    testWidgets(
      'renders security warning, terms notice, and keychain assurance',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(cache),
            kickSessionServiceProvider.overrideWithValue(fakeService),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          buildApp(
            Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showKickSessionWarningDialog(context),
                child: const Text('Open Dialog'),
              ),
            ),
            container,
          ),
        );

        await tester.tap(find.text('Open Dialog'));
        await tester.pumpAndSettle();

        // Header and icon
        expect(find.text('Connect Kick Account'), findsOneWidget);
        expect(find.byIcon(Icons.security_rounded), findsOneWidget);

        // What session_token is
        expect(
          find.textContaining(
            'A session token grants access to your Kick account as a signed-in viewer.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Because Kick does not provide a public OAuth follows API, Viewmux extracts your session token from the integrated browser.',
          ),
          findsOneWidget,
        );

        // Keychain encryption assurance
        expect(
          find.textContaining(
            "Your token is stored encrypted in your operating system's keychain (SecureStorageService) and is never shared or logged.",
          ),
          findsOneWidget,
        );

        // Risk notice / Terms of Service
        expect(
          find.textContaining(
            "Using private session cookies is unofficial and may violate Kick's Terms of Service. Kick may invalidate the session at any time.",
          ),
          findsOneWidget,
        );

        // Primary and secondary actions
        expect(find.text('Launch Integrated Browser'), findsOneWidget);
        expect(find.text('Or paste token manually'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
      },
    );

    testWidgets('handles browser launch action and importing session token', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          kickSessionServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showKickSessionWarningDialog(context),
              child: const Text('Open Dialog'),
            ),
          ),
          container,
        ),
      );

      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      expect(fakeService.openKickSignInCalled, isFalse);

      // Tap launch integrated browser
      await tester.tap(find.text('Launch Integrated Browser'));
      await tester.pumpAndSettle();

      expect(fakeService.openKickSignInCalled, isTrue);

      // Waiting view instructions
      expect(
        find.text(
          'A browser window has opened. Log in to your Kick account on kick.com.',
        ),
        findsOneWidget,
      );
      expect(
        find.text("Once logged in, click 'Import Session Token'."),
        findsOneWidget,
      );
      expect(find.text('Import Session Token'), findsOneWidget);

      // Tap Import Session Token
      await tester.tap(find.text('Import Session Token'));
      await tester.pumpAndSettle();

      // Dialog pops and SnackBar appears
      expect(find.byType(KickSessionWarningDialog), findsNothing);
      expect(
        find.text('Kick account connected and followed channels synced.'),
        findsOneWidget,
      );

      // Account is connected
      final account = container.read(kickAuthProvider).value;
      expect(account?.sessionToken, 'browser_extracted_token_123');
    });

    testWidgets('supports manual token input and connecting with token', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          kickSessionServiceProvider.overrideWithValue(fakeService),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        buildApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showKickSessionWarningDialog(context),
              child: const Text('Open Dialog'),
            ),
          ),
          container,
        ),
      );

      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      // Expand manual entry
      await tester.tap(find.text('Or paste token manually'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Connect with Token'), findsOneWidget);

      // Enter token
      await tester.enterText(
        find.byType(TextField),
        'manual_test_session_token_555',
      );
      await tester.pumpAndSettle();

      // Tap Connect with Token
      await tester.tap(find.text('Connect with Token'));
      await tester.pumpAndSettle();

      // Dialog pops and SnackBar appears
      expect(find.byType(KickSessionWarningDialog), findsNothing);
      expect(
        find.text('Kick account connected and followed channels synced.'),
        findsOneWidget,
      );

      // Account is connected with entered token
      final account = container.read(kickAuthProvider).value;
      expect(account?.sessionToken, 'manual_test_session_token_555');
      expect(fakeService.storedToken, 'manual_test_session_token_555');
    });
  });
}
