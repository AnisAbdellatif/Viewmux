import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../data/services/external_url.dart';
import '../../../domain/media_link.dart';
import '../../../domain/models/kick_follow.dart';
import '../../../domain/models/media_ref.dart';
import '../../../domain/models/tab_route.dart';
import '../../auth/widgets/kick_account_button.dart';
import '../../chat/widgets/kick_chat_panel.dart';
import '../../kick/kick_about_section.dart';
import '../../kick/kick_channel_body.dart';
import '../../kick/kick_channel_header.dart';
import '../../kick/kick_data.dart';
import '../../kick/kick_find_channel.dart';
import '../../kick/kick_logo.dart';
import '../../kick/kick_offline_stage.dart';
import '../../kick/kick_sidebar.dart';
import '../../kick/kick_theme.dart';
import '../../kick/kick_tracker_section.dart';
import '../../kick/kick_videos_section.dart';
import '../../shell/controllers/navigation_controller.dart';
import '../../shell/controllers/tabs_controller.dart';
import '../controllers/playback_controller.dart';
import '../controllers/video_loader.dart';

/// Which Kick page this is. Each draws the same body; they differ in the
/// stage, the header's source and whether there is chat.
enum _Page { live, offline, video }

class KickChannelView extends ConsumerStatefulWidget {
  const KickChannelView({
    required this.tabId,
    required this.channel,
    required Widget this.stage,
    this.theaterMode = false,
    super.key,
  }) : _page = _Page.live,
       currentVideo = null;

  const KickChannelView.video({
    required this.tabId,
    required this.channel,
    required Widget this.stage,
    required String this.currentVideo,
    this.theaterMode = false,
    super.key,
  }) : _page = _Page.video;

  const KickChannelView.offline({
    required this.tabId,
    required this.channel,
    super.key,
  }) : _page = _Page.offline,
       stage = null,
       currentVideo = null,
       theaterMode = false;

  final int tabId;
  final String channel;
  final Widget? stage;
  final String? currentVideo;
  final bool theaterMode;
  final _Page _page;

  @override
  ConsumerState<KickChannelView> createState() => _KickChannelViewState();
}

class _KickChannelViewState extends ConsumerState<KickChannelView> {
  bool _chatOpen = true;

  void _openChannel(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return;
    final media =
        KickLink.videoOf(trimmed) ??
        KickLink.videoOf('https://$trimmed') ??
        switch (KickLink.channelOrNameOf(trimmed)) {
          final slug? => MediaRef.kick(slug),
          null => null,
        };
    if (media == null) return;
    ref.read(videoLoaderProvider(widget.tabId).notifier).load(media);
  }

  @override
  Widget build(BuildContext context) {
    final kickAuth = ref.watch(kickAuthProvider);
    final bio = widget._page != _Page.offline
        ? ref.watch(playbackProvider(widget.tabId).select((s) => s.video?.bio))
        : null;
    return Material(
      color: kickPage,
      child: LayoutBuilder(
        builder: (context, box) {
          final desktop = box.maxWidth >= 1024;
          final expanded =
              ref.watch(sidebarExpandedProvider) ?? box.maxWidth >= 1280;
          final chat = widget._page == _Page.video
              ? null
              : KickChatPanel(
                  channel: widget.channel,
                  tabId: widget.tabId,
                  onClose: () => setState(() => _chatOpen = false),
                );
          return Column(
            children: [
              if (!widget.theaterMode)
                Container(
                  height: 60,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: kickLine)),
                  ),
                  child: Row(
                    children: [
                      if (desktop)
                        IconButton(
                          tooltip: expanded
                              ? 'Collapse navigation'
                              : 'Expand navigation',
                          icon: const Icon(Icons.menu),
                          onPressed: () => ref
                              .read(sidebarExpandedProvider.notifier)
                              .set(!expanded),
                        ),
                      KickLogo(compact: box.maxWidth < 768),
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 300),
                            child: KickFindChannelField(onSubmit: _openChannel),
                          ),
                        ),
                      ),
                      // The button carries the account's own avatar; the bare icon
                      // only stands in for it when there is no room for the button.
                      if (box.maxWidth >= 600)
                        KickAccountButton(tabId: widget.tabId)
                      else
                        Tooltip(
                          message: kickAuth.value != null
                              ? 'Connected as @${kickAuth.value?.username ?? 'Kick User'}'
                              : 'Kick accounts are not connected',
                          child: Icon(
                            kickAuth.value != null
                                ? Icons.account_circle
                                : Icons.account_circle_outlined,
                            color: kickAuth.value != null
                                ? kickGreen
                                : Colors.white70,
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: KickChannelBody(
                  stage:
                      widget.stage ??
                      _OfflineStage(
                        tabId: widget.tabId,
                        channel: widget.channel,
                      ),
                  header: _ChannelHeader(
                    tabId: widget.tabId,
                    channel: widget.channel,
                    page: widget._page,
                  ),
                  videos: KickVideosSection(
                    channel: widget.channel,
                    currentUuid: widget.currentVideo,
                    onOpen: (v) => ref
                        .read(videoLoaderProvider(widget.tabId).notifier)
                        .load(v.ref),
                  ),
                  stats: KickTrackerSection(
                    key: ValueKey(widget.channel),
                    slug: widget.channel,
                  ),
                  about: KickAboutSection(
                    channel: widget.channel,
                    fallbackBio: bio,
                    onOpenLink: (url) => unawaited(openExternalUrl(url)),
                  ),
                  chat: chat,
                  chatOpen: _chatOpen,
                  onOpenChat: () => setState(() => _chatOpen = true),
                  theaterMode: widget.theaterMode,
                  nav: _Sidebar(
                    tabId: widget.tabId,
                    currentSlug: widget._page == _Page.video
                        ? null
                        : widget.channel,
                    expanded: expanded,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _OfflineStage extends ConsumerWidget {
  const _OfflineStage({required this.tabId, required this.channel});

  final int tabId;
  final String channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(kickLiveStatusProvider(channel)).value;
    return KickOfflineStage(
      name: status?.name ?? channel,
      live: status?.isLive ?? false,
      onWatchLive: () => ref
          .read(videoLoaderProvider(tabId).notifier)
          .load(MediaRef.kick(channel)),
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.tabId,
    required this.currentSlug,
    required this.expanded,
  });
  final int tabId;
  final String? currentSlug;
  final bool expanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(kickAuthProvider).value != null;
    final followed = ref.watch(followedChannelsProvider);
    final recommended = ref.watch(recommendedChannelsProvider);
    return KickSidebar(
      expanded: expanded,
      currentSlug: currentSlug,
      followed: followed.value ?? const [],
      loadingFollowed: followed.isLoading,
      refreshing: followed.isLoading || recommended.isLoading,
      followedHeading: signedIn ? 'FOLLOWED CHANNELS' : 'VIEWMUX FOLLOWS',
      emptyFollowedLabel: signedIn
          ? 'No followed channels'
          : 'Connect an account to see follows',
      recommended: recommended.value ?? const [],
      onHome: () => ref
          .read(navigationProvider(tabId).notifier)
          .go(const ProviderHomeRoute(MediaSite.kick)),
      onSelect: (slug) => ref
          .read(videoLoaderProvider(tabId).notifier)
          .load(MediaRef.kick(slug)),

      onRefresh: ref.read(followedChannelsProvider.notifier).refresh,
      onOpenInNewTab: (slug) {
        final id = ref.read(tabsProvider.notifier).open();
        ref.read(videoLoaderProvider(id).notifier).load(MediaRef.kick(slug));
      },
    );
  }
}

class KickFollowButton extends ConsumerWidget {
  const KickFollowButton({required this.channel, super.key});

  final String channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFollowed = ref.watch(
      preferencesProvider.select(
        (p) => p.kickFollows.any((f) => f.slug == channel.toLowerCase()),
      ),
    );
    return Tooltip(
      message: isFollowed ? 'Unfollow channel' : 'Follow channel',
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: isFollowed ? kickSurface : kickGreen,
          foregroundColor: isFollowed ? Colors.white : Colors.black,
          side: isFollowed ? const BorderSide(color: kickLine) : null,
        ),
        onPressed: () {
          ref
              .read(preferencesProvider.notifier)
              .toggleKickFollow(KickFollow(slug: channel, name: channel));
        },
        child: Text(isFollowed ? 'Following' : 'Follow'),
      ),
    );
  }
}

/// The row under the video, with the desktop's own actions: bell, follow, gift
/// and subscribe. Everything else is [KickChannelHeader], shared with the web.
class _ChannelHeader extends ConsumerWidget {
  const _ChannelHeader({
    required this.tabId,
    required this.channel,
    required this.page,
  });

  final int tabId;
  final String channel;
  final _Page page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String name;
    final String title;
    final String? avatarUrl;

    if (page == _Page.offline) {
      final status = ref.watch(kickLiveStatusProvider(channel)).value;
      name = status?.name ?? channel;
      title = '';
      avatarUrl = status?.avatarUrl;
    } else {
      final video = ref.watch(playbackProvider(tabId).select((s) => s.video));
      if (video == null) return const SizedBox.shrink();
      name = (video.uploader?.isNotEmpty ?? false)
          ? video.uploader!
          : (page == _Page.video ? channel : video.id);
      title = video.title;
      avatarUrl = video.avatarUrl;
    }

    final followed = ref.watch(
      preferencesProvider.select(
        (p) => p.kickFollows.any((f) => f.slug == channel.toLowerCase()),
      ),
    );
    void openOnKick() =>
        unawaited(openExternalUrl(Uri.https('kick.com', '/$channel')));
    Widget square(String tip, Widget icon, VoidCallback onTap) => Tooltip(
      message: tip,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: kickSurface,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
        ),
        onPressed: onTap,
        child: icon,
      ),
    );

    return KickChannelHeader(
      slug: channel,
      name: name,
      title: title,
      avatarUrl: avatarUrl,
      live: page == _Page.live,
      subtitle: switch (page) {
        _Page.live => null,
        _Page.offline => 'Offline',
        _Page.video => 'Past broadcast',
      },
      actions: [
        square(
          'Notifications (on kick.com)',
          const Icon(Icons.notifications_none),
          openOnKick,
        ),
        square(
          followed ? 'Unfollow channel' : 'Follow channel',
          Icon(
            followed ? Icons.favorite : Icons.favorite_border,
            color: followed ? kickGreen : null,
          ),
          () => ref
              .read(preferencesProvider.notifier)
              .toggleKickFollow(KickFollow(slug: channel, name: channel)),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: kickSurface,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 48),
          ),
          onPressed: openOnKick,
          icon: const Icon(Icons.card_giftcard),
          label: const Text('Gift Subs'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: kickGreen,
            foregroundColor: Colors.black,
            minimumSize: const Size(0, 48),
          ),
          onPressed: openOnKick,
          icon: const Icon(Icons.auto_awesome_outlined),
          label: const Text('Subscribe'),
        ),
      ],
    );
  }
}
