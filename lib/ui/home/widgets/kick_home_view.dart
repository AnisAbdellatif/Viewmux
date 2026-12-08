import 'package:material_ui/material_ui.dart';

import '../../auth/widgets/kick_account_button.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../domain/media_link.dart';
import '../../../domain/models/kick_follow.dart';
import '../../../domain/models/media_ref.dart';
import '../../kick/kick_find_channel.dart';
import '../../kick/kick_live_card.dart';
import '../../kick/kick_sidebar.dart';
import '../../kick/kick_logo.dart';
import '../../kick/kick_theme.dart';
import '../../player/controllers/video_loader.dart';
import '../../shell/controllers/tabs_controller.dart';

/// Kick provider home page: header, navigation sidebar, followed live streams,
/// quick channel launcher, and streaming guidance.
class KickHomeView extends ConsumerWidget {
  const KickHomeView({required this.tabId, super.key});

  final int tabId;

  void _openChannel(WidgetRef ref, String input) {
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
    ref.read(videoLoaderProvider(tabId).notifier).load(media);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final follows = ref.watch(preferencesProvider.select((p) => p.kickFollows));
    final followedAsync = ref.watch(followedChannelsProvider);
    final featured = ref.watch(recommendedChannelsProvider);
    final kickAuth = ref.watch(kickAuthProvider);
    // Show cached local follows immediately while live statuses are fetched so
    // the Following section does not appear out of nowhere above Recommended.
    final followed =
        followedAsync.value ??
        [
          for (final f in follows)
            KickChannelStatus(
              slug: f.slug,
              name: f.name,
              avatarUrl: f.avatarUrl,
            ),
        ];
    final loadingFollows =
        followed.isNotEmpty && (followedAsync.isLoading || kickAuth.isLoading);
    void retry() => ref.invalidate(recommendedChannelsProvider);
    void open(String slug) => _openChannel(ref, slug);

    return Material(
      color: kickPage,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            Container(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: kickLine)),
              ),
              child: Row(
                children: [
                  const KickLogo(height: 24),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: KickFindChannelField(
                          onSubmit: (input) => _openChannel(ref, input),
                        ),
                      ),
                    ),
                  ),
                  // The bare icon only stands in for the button when there is no room.
                  if (box.maxWidth >= 600)
                    KickAccountButton(tabId: tabId)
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
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (box.maxWidth >= 1024) _Sidebar(onSelectChannel: open),
                  Expanded(
                    // Same layout as the web home: Following, then Recommended.
                    child: CustomScrollView(
                      slivers: [
                        ..._following(followed, open, loading: loadingFollows),
                        ...featured.when(
                          loading: () => [
                            if (followed.isNotEmpty)
                              const _Title('Recommended'),
                            const SliverFillRemaining(
                              hasScrollBody: false,
                              child: Center(child: CircularProgressIndicator()),
                            ),
                          ],
                          error: (e, _) => [
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: _Message(
                                icon: Icons.cloud_off_outlined,
                                text: '$e',
                                onRetry: retry,
                              ),
                            ),
                          ],
                          data: (list) {
                            // Same as the sidebar: never repeat a followed channel.
                            final followedSlugs = {
                              for (final c in followed) c.slug.toLowerCase(),
                            };
                            final live = [
                              for (final c in list)
                                if (c.isLive &&
                                    !followedSlugs.contains(
                                      c.slug.toLowerCase(),
                                    ))
                                  c,
                            ];
                            if (live.isEmpty) {
                              return [
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: _Message(
                                    icon: Icons.nights_stay_outlined,
                                    text: 'No channels are live right now.',
                                    onRetry: retry,
                                  ),
                                ),
                              ];
                            }
                            return [
                              if (followed.isNotEmpty)
                                const _Title('Recommended'),
                              _grid(live, open),
                            ];
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Live follows as cards, the rest as chips, so the list is all of them.
  static List<Widget> _following(
    List<KickChannelStatus> followed,
    ValueChanged<String> open, {
    bool loading = false,
  }) {
    if (followed.isEmpty) return const [];
    final live = [
      for (final c in followed)
        if (c.isLive) c,
    ];
    final offline = [
      for (final c in followed)
        if (!c.isLive) c,
    ];
    return [
      _Title('Following', loading: loading),
      if (live.isNotEmpty) _grid(live, open),
      if (offline.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in offline)
                  ActionChip(
                    avatar: CircleAvatar(
                      backgroundColor: kickSurface,
                      foregroundImage: c.avatarUrl == null
                          ? null
                          : ResizeImage(NetworkImage(c.avatarUrl!), width: 96),
                      child: Text(
                        (c.name ?? c.slug).characters.first.toUpperCase(),
                      ),
                    ),
                    label: Text(c.name ?? c.slug),
                    onPressed: () => open(c.slug),
                  ),
              ],
            ),
          ),
        ),
    ];
  }

  static Widget _grid(
    List<KickChannelStatus> live,
    ValueChanged<String> open,
  ) => SliverPadding(
    padding: const EdgeInsets.all(24),
    sliver: SliverGrid.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 360,
        mainAxisExtent: 290,
        crossAxisSpacing: 20,
        mainAxisSpacing: 20,
      ),
      itemCount: live.length,
      itemBuilder: (context, i) =>
          KickLiveCard(status: live[i], onOpen: () => open(live[i].slug)),
    ),
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.loading = false});
  final String text;
  final bool loading;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Row(
        children: [
          Text(
            text,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          if (loading) ...[
            const SizedBox(width: 10),
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ],
        ],
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    required this.onRetry,
  });
  final IconData icon;
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: kickMuted),
        const SizedBox(height: 12),
        Text(text, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.onSelectChannel});

  final ValueChanged<String> onSelectChannel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final follows = ref.watch(preferencesProvider.select((p) => p.kickFollows));
    final followed = ref.watch(followedChannelsProvider);
    final recommended = ref.watch(recommendedChannelsProvider);
    final signedIn = ref.watch(kickAuthProvider).value != null;
    return KickSidebar(
      expanded: true,
      // Until the statuses arrive, the local follows show as offline rows.
      followed:
          followed.value ??
          [
            for (final f in follows)
              KickChannelStatus(
                slug: f.slug,
                name: f.name,
                avatarUrl: f.avatarUrl,
              ),
          ],
      loadingFollowed: followed.isLoading,
      refreshing: followed.isLoading || recommended.isLoading,
      followedHeading: signedIn ? 'FOLLOWED CHANNELS' : 'VIEWMUX FOLLOWS',
      emptyFollowedLabel: 'No followed channels',
      recommended: recommended.value ?? const [],
      onSelect: onSelectChannel,
      onRefresh: ref.read(followedChannelsProvider.notifier).refresh,
      onOpenInNewTab: (slug) {
        final id = ref.read(tabsProvider.notifier).open();
        ref.read(videoLoaderProvider(id).notifier).load(MediaRef.kick(slug));
      },
    );
  }
}
