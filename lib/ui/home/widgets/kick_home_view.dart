import 'package:material_ui/material_ui.dart';

import '../../auth/widgets/kick_account_button.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../domain/media_link.dart';
import '../../../domain/models/kick_follow.dart';
import '../../../domain/models/media_ref.dart';
import '../../kick/kick_live_card.dart';
import '../../kick/kick_sidebar.dart';
import '../../kick/kick_logo.dart';
import '../../kick/kick_theme.dart';
import '../../player/controllers/video_loader.dart';

/// Kick provider home page: header, navigation sidebar, followed live streams,
/// quick channel launcher, and streaming guidance.
class KickHomeView extends ConsumerWidget {
  const KickHomeView({required this.tabId, super.key});

  final int tabId;

  void _openChannel(WidgetRef ref, String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return;
    final media =
        MediaLink.parse(trimmed) ??
        MediaRef.kick(
          trimmed
              .replaceAll(RegExp(r'^https?://(www\.)?kick\.com/'), '')
              .split('/')[0]
              .split('?')[0],
        );
    ref.read(videoLoaderProvider(tabId).notifier).load(media);
  }

  Future<void> _showFindChannelDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final slug = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Kick channel'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Channel name or URL',
            hintText: 'e.g. xqc or kick.com/channel',
          ),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_\-/:.]')),
          ],
          onSubmitted: (s) {
            if (s.trim().isNotEmpty) Navigator.pop(ctx, s.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (slug != null && slug.isNotEmpty) {
      _openChannel(ref, slug);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final followed = ref.watch(followedChannelsProvider).value ?? const [];
    final featured = ref.watch(recommendedChannelsProvider);
    final kickAuth = ref.watch(kickAuthProvider);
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
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: kickLine),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                          icon: const Icon(Icons.search, size: 18),
                          label: const Text('Find channel'),
                          onPressed: () => _showFindChannelDialog(context, ref),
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
                        ..._following(followed, open),
                        ...featured.when(
                          loading: () => const [
                            SliverFillRemaining(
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
                            final live = [
                              for (final c in list)
                                if (c.isLive) c,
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
    ValueChanged<String> open,
  ) {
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
      const _Title('Following'),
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
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Text(
        text,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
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
      followedHeading: signedIn ? 'FOLLOWED CHANNELS' : 'VIEWMUX FOLLOWS',
      emptyFollowedLabel: 'No followed channels',
      recommended: ref.watch(recommendedChannelsProvider).value ?? const [],
      onSelect: onSelectChannel,
    );
  }
}
