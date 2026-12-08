import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../../domain/models/kick_follow.dart';
import '../account/account_providers.dart';
import '../../ui/kick/kick_live_card.dart';
import '../../ui/kick/kick_theme.dart';
import 'kick_header.dart';
import 'web_sidebar.dart';

/// Live recommended channels (featured ones when signed out); a tap opens `/<slug>`.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    web.document.title = 'Viewmux';
    final featured = ref.watch(recommendedProvider);
    void retry() => ref.invalidate(recommendedProvider);
    return Scaffold(
      backgroundColor: kickPage,
      body: Column(
        children: [
          const KickHeader(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (box.maxWidth >= 1024) const WebSidebar(),
                  Expanded(child: _body(ref, featured, retry)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(
    WidgetRef ref,
    AsyncValue<List<KickChannelStatus>> featured,
    VoidCallback retry,
  ) {
    final followed = ref.watch(followedProvider).value ?? const [];
    final followedSlugs = {for (final c in followed) c.slug.toLowerCase()};
    return CustomScrollView(
      slivers: [
        ..._following(followed),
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
                if (c.isLive && !followedSlugs.contains(c.slug.toLowerCase()))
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
              if (ref.watch(accountProvider).value?.canFollowed ?? false)
                const _Title('Recommended'),
              _grid(live),
            ];
          },
        ),
      ],
    );
  }

  /// The viewer's followed channels (session-token sign-in only): live ones as
  /// cards, the rest as chips so the list is all of them.
  static List<Widget> _following(List<KickChannelStatus> followed) {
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
      if (live.isNotEmpty) _grid(live),
      if (offline.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final c in offline) _OfflineChip(channel: c)],
            ),
          ),
        ),
    ];
  }

  static Widget _grid(List<KickChannelStatus> live) => SliverPadding(
    padding: const EdgeInsets.all(24),
    sliver: SliverGrid.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 360,
        mainAxisExtent: 290,
        crossAxisSpacing: 20,
        mainAxisSpacing: 20,
      ),
      itemCount: live.length,
      itemBuilder: (context, i) => KickLiveCard(
        status: live[i],
        onOpen: () => Navigator.pushNamed(context, '/${live[i].slug}'),
      ),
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

class _OfflineChip extends StatelessWidget {
  const _OfflineChip({required this.channel});
  final KickChannelStatus channel;

  @override
  Widget build(BuildContext context) {
    final name = channel.name ?? channel.slug;
    return ActionChip(
      avatar: CircleAvatar(
        backgroundColor: kickSurface,
        foregroundImage: channel.avatarUrl == null
            ? null
            : NetworkImage(channel.avatarUrl!),
        child: Text(name.characters.first.toUpperCase()),
      ),
      label: Text(name),
      onPressed: () => Navigator.pushNamed(context, '/${channel.slug}'),
    );
  }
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
