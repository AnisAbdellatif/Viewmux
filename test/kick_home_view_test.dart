import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import 'package:viewmux/data/repositories/kick_follows_repository.dart';
import 'package:viewmux/data/services/kick_api_client.dart';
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

class _DelayedKickAuth extends KickAuthController {
  _DelayedKickAuth(this.completer);
  final Completer<KickAccount?> completer;

  @override
  Future<KickAccount?> build() => completer.future;
}

class _RecordingHttpClient extends Fake implements HttpClient {
  final List<Uri> requestedUrls = [];
  final List<String?> authHeaders = [];

  @override
  set userAgent(String? value) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    requestedUrls.add(url);
    return _RecordingHttpRequest(this);
  }
}

class _RecordingHttpRequest extends Fake implements HttpClientRequest {
  _RecordingHttpRequest(this.client);
  final _RecordingHttpClient client;

  @override
  final HttpHeaders headers = _RecordingHeaders();

  @override
  Future<HttpClientResponse> close() async {
    client.authHeaders.add(headers.value('authorization'));
    return _RecordingHttpResponse(200, '{"data":{"livestreams":[]}}');
  }
}

class _RecordingHeaders extends Fake implements HttpHeaders {
  final Map<String, String> _map = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => _map[name.toLowerCase()];
}

class _RecordingHttpResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _RecordingHttpResponse(this.statusCode, String body)
    : super(Stream<List<int>>.value(utf8.encode(body)));

  @override
  final int statusCode;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
        expect(find.text('Following'), findsOneWidget);
        expect(find.text('LIVE'), findsWidgets);
        expect(find.text('12.5K viewers'), findsOneWidget);
        expect(find.text('Playing Big Game'), findsOneWidget);

        // Offline follows are chips
        expect(find.widgetWithText(ActionChip, 'Streamer Two'), findsOneWidget);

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

    testWidgets(
      'keeps Following above Recommended while follow statuses are still loading',
      (tester) async {
        final statusCompleter = Completer<KickChannelStatus>();
        final mockRepo = KickFollowsRepository(
          fetch: (_) => statusCompleter.future,
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(cache),
            kickFollowsRepositoryProvider.overrideWithValue(mockRepo),
            kickAuthProvider.overrideWith(FakeSignedInKickAuth.new),
            recommendedChannelsProvider.overrideWith(
              (ref) async => const [
                KickChannelStatus(
                  slug: 'rec1',
                  name: 'Rec One',
                  live: KickLiveSession(title: 'Rec Stream', viewerCount: 500),
                ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(preferencesProvider.notifier)
            .toggleKickFollow(
              KickFollow(slug: 'streamer1', name: 'Streamer One'),
            );

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          buildApp(const KickHomeView(tabId: 1), container),
        );
        // Let auth and recommended resolve while follow status stays pending.
        await tester.pump();
        await tester.pump();

        expect(find.text('Following'), findsOneWidget);
        expect(find.text('Recommended'), findsOneWidget);
        expect(find.text('Rec Stream'), findsOneWidget);
        expect(find.widgetWithText(ActionChip, 'Streamer One'), findsOneWidget);
        expect(
          find.descendant(
            of: find
                .ancestor(
                  of: find.text('Following'),
                  matching: find.byType(Row),
                )
                .first,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(find.text('Following')).dy,
          lessThan(tester.getTopLeft(find.text('Recommended')).dy),
        );

        statusCompleter.complete(
          const KickChannelStatus(
            slug: 'streamer1',
            name: 'Streamer One',
            live: KickLiveSession(
              title: 'Playing Big Game',
              viewerCount: 12500,
              category: 'Gaming',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Playing Big Game'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      },
    );

    testWidgets(
      'recommendedChannelsProvider waits for kickAuthProvider before fetching',
      (tester) async {
        final authCompleter = Completer<KickAccount?>();
        final httpClient = _RecordingHttpClient();

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(cache),
            kickApiProvider.overrideWithValue(
              KickApiClient(client: httpClient),
            ),
            kickAuthProvider.overrideWith(
              () => _DelayedKickAuth(authCompleter),
            ),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(
          recommendedChannelsProvider,
          (_, _) {},
          fireImmediately: true,
        );
        addTearDown(sub.close);

        await tester.pump();
        expect(httpClient.requestedUrls, isEmpty);

        authCompleter.complete(
          KickAccount(
            sessionToken: 'session_abc',
            username: 'viewer',
            connectedAt: DateTime.now(),
          ),
        );
        await tester.pumpAndSettle();
        final state = container.read(recommendedChannelsProvider);
        expect(state, isA<AsyncData<List<KickChannelStatus>>>());
        expect(state.requireValue, isEmpty);
        expect(httpClient.requestedUrls, hasLength(1));
        expect(httpClient.authHeaders, ['Bearer session_abc']);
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
