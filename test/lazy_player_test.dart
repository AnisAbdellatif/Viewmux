import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/data/repositories/video_repository.dart';
import 'package:viewmux/data/services/kick_api_client.dart';
import 'package:viewmux/data/services/yt_dlp_service.dart';
import 'package:viewmux/domain/models/media_ref.dart';
import 'package:viewmux/domain/models/media_track.dart';
import 'package:viewmux/domain/models/resolved_video.dart';
import 'package:viewmux/domain/models/tab_route.dart';
import 'package:viewmux/playback/fvp_player.dart';
import 'package:viewmux/ui/player/controllers/playback_controller.dart';
import 'package:viewmux/ui/player/controllers/video_loader.dart';
import 'package:viewmux/ui/shell/controllers/navigation_controller.dart';
import 'package:viewmux/ui/shell/controllers/tabs_controller.dart';

final class _FakePlaybackState extends Notifier<PlaybackState> {
  _FakePlaybackState(this.tabId);

  final int tabId;

  @override
  PlaybackState build() =>
      const PlaybackState(phase: PlaybackPhase.idle, generation: 0);

  void emit(PlaybackState next) => state = next;
}

final _fakePlaybackStateProvider =
    NotifierProvider.family<_FakePlaybackState, PlaybackState, int>(
      _FakePlaybackState.new,
    );

final class _InterceptingHttpClient implements HttpClient {
  _InterceptingHttpClient(this._onRequest);

  final Future<HttpClientRequest> Function(Uri url) _onRequest;

  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => _onRequest(url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _onRequest(url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

  test(
    'tab lifecycle and watching loader/navigation never instantiate a player',
    () {
      var playerBuilds = 0;
      var playbackBuilds = 0;
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          fvpPlayerProvider.overrideWith((ref, tabId) {
            playerBuilds++;
            throw StateError('fvpPlayerProvider($tabId) must stay lazy');
          }),
          // Riverpod's weak listener creates an unflushed element for
          // playbackProvider without calling build(), so counting build()
          // verifies PlaybackController stays uninitialized too.
          playbackProvider.overrideWithBuild((ref, notifier) {
            playbackBuilds++;
            throw StateError(
              'playbackProvider(${notifier.tabId}) must stay lazy',
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      void expectNoPlayers(Iterable<int> ids) {
        expect(playerBuilds, 0);
        expect(playbackBuilds, 0);
        for (final id in ids) {
          expect(container.read(fvpPlayerProvider(id).exists), isFalse);
        }
      }

      final tabs = container.read(tabsProvider.notifier);
      final firstId = container.read(tabsProvider).activeId;

      final loaderSub0 = container.listen(
        videoLoaderProvider(firstId),
        (_, _) {},
      );
      final navSub0 = container.listen(navigationProvider(firstId), (_, _) {});
      addTearDown(loaderSub0.close);
      addTearDown(navSub0.close);
      expectNoPlayers([firstId]);

      // Open a second tab and watch its loader + navigation too.
      tabs.open();
      final secondId = container.read(tabsProvider).activeId;
      final loaderSub1 = container.listen(
        videoLoaderProvider(secondId),
        (_, _) {},
      );
      final navSub1 = container.listen(navigationProvider(secondId), (_, _) {});
      addTearDown(loaderSub1.close);
      addTearDown(navSub1.close);
      expectNoPlayers([firstId, secondId]);

      // Switch active tabs and reorder them.
      tabs.select(firstId);
      tabs.reorder(0, 1);
      tabs.select(secondId);
      expectNoPlayers([firstId, secondId]);

      // Close and release an untouched tab.
      tabs.close(secondId);
      loaderSub1.close();
      navSub1.close();
      tabs.release(secondId);
      expectNoPlayers([firstId, secondId]);
    },
  );

  test(
    'navigating from WatchRoute to HomeRoute without a player stays lazy',
    () {
      var playerBuilds = 0;
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          fvpPlayerProvider.overrideWith((ref, tabId) {
            playerBuilds++;
            throw StateError('fvpPlayerProvider($tabId) must stay lazy');
          }),
        ],
      );
      addTearDown(container.dispose);

      final tabId = container.read(tabsProvider).activeId;
      final nav = container.read(navigationProvider(tabId).notifier);
      const watch = WatchRoute(media: MediaRef.youtube('dQw4w9WgXcQ'));

      nav.go(watch);
      expect(container.read(navigationProvider(tabId)).current, watch);
      expect(playerBuilds, 0);
      expect(container.read(fvpPlayerProvider(tabId).exists), isFalse);

      // Leave WatchRoute via go() and via back().
      nav.go(const HomeRoute());
      expect(
        container.read(navigationProvider(tabId)).current,
        const HomeRoute(),
      );
      expect(playerBuilds, 0);
      expect(container.read(fvpPlayerProvider(tabId).exists), isFalse);

      nav.go(watch);
      nav.back();
      expect(
        container.read(navigationProvider(tabId)).current,
        const HomeRoute(),
      );
      expect(playerBuilds, 0);
      expect(container.read(fvpPlayerProvider(tabId).exists), isFalse);
    },
  );

  test(
    'VideoLoader weak listener triggers reconnect once playbackProvider is initialized and connection drops',
    () async {
      var playerBuilds = 0;
      var playbackBuilds = 0;
      final reconnectRequested = Completer<Uri>();
      final releaseGate = Completer<void>();

      final fakeClient = _InterceptingHttpClient((url) async {
        if (!reconnectRequested.isCompleted) {
          reconnectRequested.complete(url);
        }
        await releaseGate.future;
        throw const SocketException('aborted after test assertion');
      });

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(cache),
          fvpPlayerProvider.overrideWith((ref, tabId) {
            playerBuilds++;
            throw StateError('fvpPlayerProvider($tabId) must not be built');
          }),
          playbackProvider.overrideWithBuild((ref, notifier) {
            playbackBuilds++;
            return ref.watch(_fakePlaybackStateProvider(notifier.tabId));
          }),
          videoRepositoryProvider.overrideWithValue(
            VideoRepository(
              ytDlp: YtDlpService(),
              kick: KickApiClient(client: fakeClient),
              useLowLatency: false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final tabId = container.read(tabsProvider).activeId;

      // Watching VideoLoader before playbackProvider exists keeps playback lazy.
      final loaderSub = container.listen(videoLoaderProvider(tabId), (_, _) {});
      addTearDown(loaderSub.close);
      expect(playbackBuilds, 0);
      expect(playerBuilds, 0);
      expect(container.read(fvpPlayerProvider(tabId).exists), isFalse);

      final demoVideo = ResolvedVideo(
        id: 'demo-channel',
        site: MediaSite.kick,
        kind: MediaKind.channel,
        title: 'Demo live stream',
        isLive: true,
        videoTracks: [
          VideoTrack(
            formatId: '1080p',
            url: Uri.parse('https://example.invalid/stream.m3u8'),
            height: 1080,
            hasAudio: true,
            isAdaptive: true,
          ),
        ],
        resolvedAt: DateTime(2026),
      );

      // Put the tab on the matching WatchRoute so _reconnect() is not superseded.
      container
          .read(navigationProvider(tabId).notifier)
          .go(WatchRoute(media: demoVideo.ref, title: demoVideo.title));

      // Later initialize playbackProvider(tabId) with a playing stream.
      container
          .read(_fakePlaybackStateProvider(tabId).notifier)
          .emit(
            PlaybackState(
              phase: PlaybackPhase.playing,
              generation: 1,
              video: demoVideo,
              isLive: true,
              connectionLost: false,
            ),
          );
      final playbackSub = container.listen(playbackProvider(tabId), (_, _) {});
      addTearDown(playbackSub.close);

      expect(playbackBuilds, 1);
      expect(reconnectRequested.isCompleted, isFalse);

      // Simulate a connection dropout: the weak listener must fire _reconnect().
      container
          .read(_fakePlaybackStateProvider(tabId).notifier)
          .emit(
            PlaybackState(
              phase: PlaybackPhase.buffering,
              generation: 1,
              video: demoVideo,
              isLive: true,
              connectionLost: true,
            ),
          );

      final requestedUrl = await reconnectRequested.future.timeout(
        const Duration(seconds: 2),
      );
      expect(requestedUrl.toString(), contains('demo-channel'));

      // Release the tab before unblocking the fake HTTP request so _reconnect()
      // exits cleanly via stop() without touching fvpPlayerProvider.
      loaderSub.close();
      playbackSub.close();
      container.read(tabsProvider.notifier).release(tabId);
      releaseGate.complete();
      await Future<void>.delayed(Duration.zero);

      expect(playerBuilds, 0);
      expect(container.read(fvpPlayerProvider(tabId).exists), isFalse);
    },
  );
}
