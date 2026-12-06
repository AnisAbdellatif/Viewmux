/// Composition root, so the app's wiring is readable in one place rather than
/// scattered through the widget tree.
///
/// Written without `@riverpod` code generation on purpose: Riverpod's own docs
/// call generation optional and worth adopting only in a project that already
/// runs a builder for something else. This one does not, and a build_runner
/// step would cost more than it saves here.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/channel_repository.dart';
import '../data/repositories/comments_repository.dart';
import '../data/repositories/kick_chat_repository.dart';
import '../data/repositories/kick_follows_repository.dart';
import '../data/repositories/playback_log.dart';
import '../data/repositories/search_repository.dart';
import '../data/repositories/video_repository.dart';
import '../data/services/kick_api_client.dart';
import '../data/services/kick_session_service.dart';
import '../data/services/kick_tracker_client.dart';
import '../data/services/low_latency_hls_proxy.dart';
import '../data/services/managed_browser_service.dart';
import '../data/services/process_sampler.dart';
import '../data/services/secure_storage_service.dart';
import '../data/services/window_service.dart';
import '../data/services/return_youtube_dislike.dart';
import '../data/services/youtube_progress_service.dart';
import '../data/services/yt_dlp_service.dart';
import '../data/services/yt_dlp_updater.dart';
import '../data/services/youtube_session_service.dart';
import '../ui/auth/controllers/youtube_account_controller.dart';
import '../domain/models/kick_account.dart';
import '../domain/models/kick_follow.dart';
import '../playback/fvp_player.dart';
import '../playback/shared_cache_budget.dart';
import '../ui/auth/controllers/kick_auth_controller.dart';
import '../ui/shell/controllers/tabs_controller.dart';
import 'preferences.dart';

/// The window service is created and initialised in `main`, before `runApp`,
/// so this provider exists only to be
/// overridden and throws if that is ever forgotten.
final windowServiceProvider = Provider<WindowService>(
  (ref) => throw UnimplementedError(
    'windowServiceProvider must be overridden in ProviderScope',
  ),
);

final processSamplerProvider = Provider<ProcessSampler>(
  (ref) => ProcessSampler.forPlatform(),
);

final managedBrowserServiceProvider = Provider<ManagedBrowserService>(
  (ref) => ManagedBrowserService(),
);

/// Rebuilt when the sign-in changes, which drops VideoRepository's cache too —
/// otherwise a video resolved anonymously would keep its old formats.
final returnYoutubeDislikeProvider = Provider<ReturnYoutubeDislike>(
  (ref) => ReturnYoutubeDislike(),
);

/// The resume bars from the viewer's own YouTube history, read with the session
/// cookies. Rebuilt on sign-in or out, like the services that use the session.
final youtubeProgressServiceProvider = Provider<YoutubeProgressService>(
  (ref) =>
      YoutubeProgressService(session: ref.watch(youtubeSessionServiceProvider)),
);

final ytDlpServiceProvider = Provider<YtDlpService>((ref) {
  final signedIn = ref.watch(youtubeSignedInProvider);
  return YtDlpService(
    managedExecutable: ref.watch(ytDlpUpdaterProvider).managedPath,
    session: signedIn ? ref.watch(youtubeSessionServiceProvider) : null,
  );
});

final ytDlpUpdaterProvider = Provider<YtDlpUpdater>(
  (ref) => YtDlpUpdater(home: ref.watch(managedBrowserServiceProvider).home),
);

/// The YouTube sign-in, kept in the keychain.
final youtubeSessionServiceProvider = Provider<YoutubeSessionService>(
  (ref) => YoutubeSessionService(storage: ref.watch(secureStorageProvider)),
);

final youtubeAccountProvider =
    AsyncNotifierProvider<YoutubeAccountController, YoutubeAccount>(
      YoutubeAccountController.new,
    );

/// Whether yt-dlp is signed in to YouTube. False while the keychain is still
/// being read, so the first frame is anonymous and then flips once.
final youtubeSignedInProvider = Provider<bool>(
  (ref) => ref.watch(
    youtubeAccountProvider.select((a) => a.value?.signedIn ?? false),
  ),
);

/// Encrypted storage for anything that must not sit in plain-text
/// preferences: the Kick session token and the YouTube cookie jar.
final secureStorageProvider = Provider<SecureStorageService>(
  (ref) => SecureStorageService(),
);

final commentsRepositoryProvider = Provider<CommentsRepository>(
  (ref) => CommentsRepository(ytDlp: ref.watch(ytDlpServiceProvider)),
);

final channelRepositoryProvider = Provider<ChannelRepository>(
  (ref) => ChannelRepository(
    ytDlp: ref.watch(ytDlpServiceProvider),
    store: ref.watch(sharedPreferencesProvider),
  ),
);

/// A channel's avatar, or null when there isn't one to be had.
///
/// A failed lookup (offline, no yt-dlp) is swallowed by the repository: an
/// avatar is decoration and never blocks playback.
final channelAvatarProvider = FutureProvider.family<String?, String>(
  (ref, channelId) => ref.watch(channelRepositoryProvider).avatarUrl(channelId),
);

final searchRepositoryProvider = Provider<SearchRepository>(
  (ref) => SearchRepository(ytDlp: ref.watch(ytDlpServiceProvider)),
);

final kickApiProvider = Provider<KickApiClient>((ref) => KickApiClient());

final kickApiClientProvider = kickApiProvider;

final kickTrackerClientProvider = Provider<KickTrackerClient>(
  (ref) => KickTrackerClient(),
);

final kickSessionServiceProvider = Provider<KickSessionService>((ref) {
  return KickSessionService(
    managedBrowser: ref.watch(managedBrowserServiceProvider),
    secureStorage: ref.watch(secureStorageProvider),
  );
});

final kickAuthProvider =
    AsyncNotifierProvider<KickAuthController, KickAccount?>(
      KickAuthController.new,
    );

/// The sidebar's recommended channels. Rebuilds when the account changes, so
/// signing in swaps the featured list for the personal one.
final recommendedChannelsProvider = FutureProvider<List<KickChannelStatus>>((
  ref,
) async {
  final api = ref.watch(kickApiProvider);
  // Wait for session restore/login before fetching so startup does not
  // load guest featured streams and then immediately replace them.
  final sessionToken = await ref
      .watch(kickAuthProvider.future)
      .then((a) => a?.sessionToken, onError: (_) => null);
  return api.recommended(sessionToken: sessionToken);
});

final kickFollowsRepositoryProvider = Provider<KickFollowsRepository>((ref) {
  final client = ref.watch(kickApiClientProvider);
  return KickFollowsRepository(fetch: client.channelStatus);
});

final class FollowedChannelsController
    extends AsyncNotifier<List<KickChannelStatus>> {
  bool _forceNext = false;

  @override
  Future<List<KickChannelStatus>> build() async {
    final force = _forceNext;
    _forceNext = false;
    final follows = ref.watch(preferencesProvider.select((p) => p.kickFollows));
    if (follows.isEmpty) return const [];
    final repo = ref.watch(kickFollowsRepositoryProvider);
    return repo.check(follows, force: force);
  }

  Future<void> refresh() async {
    // The sidebar's recommendations refresh together with the follows' status.
    ref.invalidate(recommendedChannelsProvider);
    _forceNext = true;
    ref.invalidateSelf();
    await future.catchError((Object _) => const <KickChannelStatus>[]);
  }
}

final followedChannelsProvider =
    AsyncNotifierProvider<FollowedChannelsController, List<KickChannelStatus>>(
      FollowedChannelsController.new,
    );

/// BetterChat's chat core, read from the assets once and started afresh for
/// every chat. Every chat runs on BetterChat's defaults until there are
/// per-user chat settings to hand it (`userSettings`).
final kickChatRepositoryProvider = Provider<KickChatRepository>(
  (ref) => KickChatRepository(),
);

/// One loopback server for the whole app, started on first use.
final lowLatencyHlsProxyProvider = Provider<LowLatencyHlsProxy>((ref) {
  // read, not watch: the cap is consulted per request, so changing it must
  // not tear down the server a playing channel is reading from.
  final proxy = LowLatencyHlsProxy(
    maxBytesPerSecond: () {
      final mbps = ref.read(preferencesProvider).maxMbps;
      return mbps == null ? null : mbps * 125000;
    },
  );
  ref.onDispose(proxy.close);
  return proxy;
});

/// Watches the low-latency choice so it applies to the next Kick channel
/// opened. Toggling it rebuilds the repository, which also drops the YouTube
/// cache — a re-resolve, not a failure, and the toggle is rarely touched.
final videoRepositoryProvider = Provider<VideoRepository>(
  (ref) => VideoRepository(
    ytDlp: ref.watch(ytDlpServiceProvider),
    kick: ref.watch(kickApiProvider),
    lowLatency: ref.watch(lowLatencyHlsProxyProvider),
    useLowLatency: ref.watch(
      preferencesProvider.select((p) => p.kickLowLatency),
    ),
    capped: ref.watch(preferencesProvider.select((p) => p.maxMbps != null)),
    rewind: ref.watch(preferencesProvider.select((p) => p.kickRewind)),
  ),
);

final playbackLogProvider = Provider<PlaybackLog>((ref) {
  final log = PlaybackLog(ref.watch(sharedPreferencesProvider));
  ref.onDispose(log.dispose);
  return log;
});

final _sharedCacheBudgetProvider = Provider((ref) => SharedCacheBudget());

/// One player per tab. libmdk holds native resources, so a tab that is closed
/// must have its provider invalidated — see `TabsController.close`.
final fvpPlayerProvider = Provider.family<FvpPlayer, int>((ref, tabId) {
  // read, not watch: the preference is the volume a *new* tab starts at, so
  // changing it later must not tear down players that are already running.
  final prefs = ref.read(preferencesProvider);
  final proxy = ref.watch(lowLatencyHlsProxyProvider);
  final player =
      FvpPlayer(
          ref.watch(_sharedCacheBudgetProvider),
          log: ref.read(playbackLogProvider),
          tabId: tabId,
          proxy: ProxyHooks(
            updatePlayhead: proxy.updatePlayhead,
            stats: proxy.statsFor,
            rewind: proxy.rewind,
            capMbps: () => ref.read(preferencesProvider).maxMbps,
          ),
        )
        ..volume = prefs.defaultVolume
        ..cacheLimit = prefs.cacheLimit
        // PlaybackController keeps this current; set here too so a video opened
        // before that controller is built still honours it.
        ..hardwareDecoding = prefs.hardwareDecoding
        // A tab off screen is read lightly; see FvpPlayer.background.
        ..background = ref.read(tabsProvider).activeId != tabId;
  ref.listen(
    tabsProvider.select((state) => state.activeId != tabId),
    (_, background) => player.background = background,
  );
  ref.listen(
    preferencesProvider.select((p) => p.cacheLimit),
    (_, limit) => player.cacheLimit = limit,
  );
  ref.onDispose(player.dispose);
  return player;
});
