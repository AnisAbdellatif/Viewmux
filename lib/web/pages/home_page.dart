import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../../domain/models/kick_follow.dart';
import '../account/account_providers.dart';
import '../providers.dart';
import 'kick_header.dart';

/// Live featured channels; a tap opens `/<slug>`.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    web.document.title = 'Viewmux';
    final featured = ref.watch(featuredChannelsProvider);
    void retry() => ref.invalidate(featuredChannelsProvider);
    return Scaffold(
      backgroundColor: kickPage,
      body: Column(
        children: [
          const KickHeader(),
          Expanded(
            child: CustomScrollView(
              slivers: [
                ..._following(ref.watch(followedProvider).value ?? const []),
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
                            text: 'No featured channels are live right now.',
                            onRetry: retry,
                          ),
                        ),
                      ];
                    }
                    return [
                      if (ref.watch(accountProvider).value?.canFollowed ??
                          false)
                        const _Title('Featured'),
                      _grid(live),
                    ];
                  },
                ),
              ],
            ),
          ),
        ],
      ),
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
      itemBuilder: (_, i) => _Card(channel: live[i]),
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

class _Card extends StatelessWidget {
  const _Card({required this.channel});
  final KickChannelStatus channel;

  @override
  Widget build(BuildContext context) {
    final live = channel.live!;
    final name = channel.name ?? channel.slug;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => Navigator.pushNamed(context, '/${channel.slug}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ColoredBox(
                    color: kickSurface,
                    child: live.thumbnailUrl == null
                        ? null
                        : Image.network(
                            live.thumbnailUrl!,
                            fit: BoxFit.cover,
                            cacheWidth: (360 * dpr).ceil(),
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                  ),
                ),
                const Positioned(
                  left: 8,
                  top: 8,
                  child: _Badge(
                    'LIVE',
                    background: Color(0xffe53935),
                    foreground: Colors.white,
                  ),
                ),
                if (live.viewerCount != null)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: _Badge(
                      '${compactCount(live.viewerCount!)} watching',
                      background: Colors.black87,
                      foreground: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: kickSurface,
                foregroundImage: channel.avatarUrl == null
                    ? null
                    : ResizeImage(
                        NetworkImage(channel.avatarUrl!),
                        width: (36 * dpr).ceil(),
                      ),
                child: Text(name.characters.first.toUpperCase()),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      live.title?.trim().isNotEmpty == true
                          ? live.title!.trim()
                          : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kickMuted),
                    ),
                    if (live.category case final category?)
                      Text(
                        category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kickGreen, fontSize: 12),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(
    this.text, {
    required this.background,
    required this.foreground,
  });
  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        text,
        style: TextStyle(
          color: foreground,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}
