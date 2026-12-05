import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/feed_video.dart';
import '../../../domain/models/media_ref.dart';
import '../../../domain/models/tab_route.dart';
import '../../../domain/media_link.dart';
import '../../home/controllers/youtube_home.dart';
import '../../home/widgets/home_view.dart';
import '../../home/widgets/kick_home_view.dart';
import '../../home/widgets/provider_picker.dart';
import '../../kick/kick_data.dart';
import '../../player/controllers/fullscreen_controller.dart';
import '../../player/controllers/video_loader.dart';
import '../../player/widgets/kick_channel_view.dart';
import '../../player/widgets/playback_log_dialog.dart';
import '../../player/widgets/search_field.dart';
import '../../player/widgets/watch_view.dart';
import '../../search/controllers/search_controller.dart';
import '../../search/widgets/search_view.dart';
import '../controllers/navigation_controller.dart';

/// One tab: a navigation bar over whichever route the tab is on.
///
/// In fullscreen the bar folds away and the video takes the whole window.
class TabView extends ConsumerWidget {
  const TabView({required this.tabId, super.key});

  final int tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A pasted link and a click in the feed both end at the same place:
    // VideoLoader navigates to whatever it resolves, so the view does not
    // parse an id out of the URL to navigate early.
    final navigation = ref.watch(navigationProvider(tabId));
    final loader = ref.watch(videoLoaderProvider(tabId));
    final fullscreen = ref.watch(fullscreenProvider);
    final canResolve = ref.watch(canResolveProvider);
    final navigator = ref.read(navigationProvider(tabId).notifier);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true):
            navigator.back,
        const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true):
            navigator.forward,
        const SingleActivator(LogicalKeyboardKey.f5): () =>
            _refresh(ref, navigation.current),
        SingleActivator(
          LogicalKeyboardKey.keyR,
          meta: defaultTargetPlatform == TargetPlatform.macOS,
          control: defaultTargetPlatform != TargetPlatform.macOS,
        ): () =>
            _refresh(ref, navigation.current),
      },
      child: Column(
        children: [
          if (!fullscreen) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back (Alt+Left)',
                    onPressed: navigation.canGoBack ? navigator.back : null,
                    icon: const Icon(Icons.arrow_back),
                  ),
                  IconButton(
                    tooltip: 'Forward (Alt+Right)',
                    onPressed: navigation.canGoForward
                        ? navigator.forward
                        : null,
                    icon: const Icon(Icons.arrow_forward),
                  ),
                  IconButton(
                    tooltip: 'Home',
                    onPressed: navigation.current is HomeRoute
                        ? null
                        : () => navigator.go(const HomeRoute()),
                    icon: const Icon(Icons.home_outlined),
                  ),
                  IconButton(
                    tooltip:
                        'Refresh (F5 / ${defaultTargetPlatform == TargetPlatform.macOS ? '⌘' : 'Ctrl+'}R)',
                    onPressed: () => _refresh(ref, navigation.current),
                    icon: const Icon(Icons.refresh),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SearchField(
                      initialText: switch (navigation.current) {
                        WatchRoute(:final watchUrl) => watchUrl,
                        SearchRoute(:final query) => query,
                        KickChannelRoute(:final slug) => MediaRef.kick(
                          slug,
                        ).pageUrl,
                        _ => '',
                      },
                      onSubmit: (input) => _submit(ref, input),
                      busy: loader.isLoading,
                      // Searching needs the API, not yt-dlp; only playback
                      // needs the binary, so a missing one warns rather than
                      // locking the field.
                    ),
                  ),
                  IconButton(
                    tooltip: 'Playback log',
                    onPressed: () =>
                        showPlaybackLog(context, ref.read(playbackLogProvider)),
                    icon: const Icon(Icons.receipt_long_outlined),
                  ),
                ],
              ),
            ),
            if (!canResolve)
              const _Banner(
                icon: Icons.extension_off_outlined,
                message:
                    'yt-dlp was not found, so YouTube will not play. Install '
                    'it and put it on your PATH, then restart Viewmux. Kick '
                    'channels play without it.',
              )
            else if (loader.hasError)
              _Banner(icon: Icons.error_outline, message: '${loader.error}'),
          ],
          Expanded(
            child: switch (navigation.current) {
              HomeRoute() => ProviderPickerView(tabId: tabId),
              ProviderHomeRoute(site: MediaSite.youtube) => HomeView(
                onOpenVideo: (video) => _open(ref, video),
              ),
              ProviderHomeRoute(site: MediaSite.kick) => KickHomeView(
                tabId: tabId,
              ),
              SearchRoute(:final query) => SearchView(
                query: query,
                onOpenVideo: (video) => _open(ref, video),
              ),
              WatchRoute() => WatchView(tabId: tabId),
              KickChannelRoute(:final slug) => KickChannelView.offline(
                key: ValueKey(('kick-offline', tabId, slug)),
                tabId: tabId,
                channel: slug,
              ),
            },
          ),
        ],
      ),
    );
  }

  /// Reloads whatever the tab is showing, bypassing session caches.
  void _refresh(WidgetRef ref, TabRoute route) {
    switch (route) {
      case WatchRoute(:final media):
        ref.read(videoLoaderProvider(tabId).notifier).load(media, fresh: true);
      case SearchRoute(:final query):
        ref.read(searchRepositoryProvider).forget(query);
        ref.invalidate(searchProvider(query));
      case ProviderHomeRoute(site: MediaSite.kick):
        ref.read(followedChannelsProvider.notifier).refresh();
      case KickChannelRoute(:final slug):
        ref.invalidate(kickLiveStatusProvider(slug));
        ref.invalidate(kickChannelAboutProvider(slug));
        ref.invalidate(kickChannelVideosProvider(slug));
      case ProviderHomeRoute(site: MediaSite.youtube):
        ref.invalidate(homeVideosProvider);
        ref.invalidate(subscriptionsProvider);
      case HomeRoute():
        break;
    }
  }

  /// A link opens; anything else is searched for. Deciding here rather than
  /// making the viewer choose is the whole point of one field.
  void _submit(WidgetRef ref, String input) {
    if (MediaLink.parse(input) case final media?) {
      ref.read(videoLoaderProvider(tabId).notifier).load(media);
      return;
    }
    final query = input.trim();
    if (query.isEmpty) return;
    ref.read(navigationProvider(tabId).notifier).go(SearchRoute(query));
  }

  /// Navigates first so the tab responds to the click immediately, then
  /// resolves; the loader's own navigation is a no-op once we are there.
  void _open(WidgetRef ref, FeedVideo video) {
    ref
        .read(navigationProvider(tabId).notifier)
        .go(WatchRoute(media: video.ref, title: video.title));
    ref.read(videoLoaderProvider(tabId).notifier).load(video.ref);
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.onErrorContainer),
              const SizedBox(width: 10),
              Expanded(
                child: SelectableText(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
