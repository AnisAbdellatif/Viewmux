import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../domain/models/kick_follow.dart';

const _surface = Color(0xff181b1f);
const _line = Color(0xff24272c);
const _green = Color(0xff53fc18);
const _muted = Color(0xffa9adb5);

/// The left rail of every Kick screen: navigation, the viewer's follows
/// (live first) and Kick's own recommendations. One widget for the home page
/// and the channel view, so a change lands in both; the screen supplies only
/// what differs — how a channel opens, which one is open, and the width.
class KickSidebar extends ConsumerWidget {
  const KickSidebar({
    required this.onSelectChannel,
    this.currentSlug,
    this.expanded = true,
    super.key,
  });

  final ValueChanged<String> onSelectChannel;

  /// The channel on screen, if any: its row is not tappable, and with none
  /// the page is the home page.
  final String? currentSlug;

  /// Labels and viewer counts, or avatars only.
  final bool expanded;

  static String _viewers(int n) => n >= 1000
      ? '${(n / 1000).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')}K'
      : '$n';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final follows = ref.watch(preferencesProvider.select((p) => p.kickFollows));
    final signedIn = ref.watch(kickAuthProvider).value != null;
    final statuses =
        ref.watch(followedChannelsProvider).value ??
        [
          for (final f in follows)
            KickChannelStatus(
              slug: f.slug,
              name: f.name,
              avatarUrl: f.avatarUrl,
            ),
        ];
    final sortedFollows = [...statuses]
      ..sort((a, b) {
        if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
        final byViewers = (b.live?.viewerCount ?? 0).compareTo(
          a.live?.viewerCount ?? 0,
        );
        return byViewers != 0
            ? byViewers
            : (a.name ?? a.slug).compareTo(b.name ?? b.slug);
      });
    // Nothing while loading or when Kick cannot be reached: recommendations
    // are a convenience, not a place to show an error. A followed channel is
    // not repeated.
    final followedSlugs = {for (final f in follows) f.slug};
    final recommended = [
      for (final c in ref.watch(recommendedChannelsProvider).value ?? const [])
        if (!followedSlugs.contains(c.slug)) c,
    ];

    Widget nav(IconData icon, String label, {bool selected = false}) => Tooltip(
      message: label,
      child: Container(
        height: 44,
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: selected ? _surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            // Collapsed, the rail minus margins and border is 39 px: take
            // whatever is there instead of a fixed width that overflows.
            Flexible(
              child: SizedBox(
                width: 44,
                child: Icon(
                  icon,
                  size: 20,
                  color: selected ? _green : Colors.white70,
                ),
              ),
            ),
            if (expanded)
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    fontSize: 14,
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    Widget section(String title) => expanded
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              title,
              style: const TextStyle(
                color: _muted,
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
            ),
          )
        : const Divider(color: _line, height: 24);

    return Container(
      width: expanded ? 240 : 56,
      decoration: const BoxDecoration(
        border: Border(right: BorderSide(color: _line)),
      ),
      child: ListView(
        primary: false,
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          nav(Icons.home_rounded, 'Home', selected: currentSlug == null),
          nav(Icons.explore_outlined, 'Browse'),
          nav(Icons.favorite_border_rounded, 'Following'),
          if (follows.isEmpty) ...[
            if (expanded) ...[
              const Divider(color: _line, height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  signedIn
                      ? 'No followed channels'
                      : 'Connect an account to see follows',
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ),
            ],
          ] else ...[
            section(signedIn ? 'FOLLOWED CHANNELS' : 'VIEWMUX FOLLOWS'),
            for (final c in sortedFollows) _row(c, c.isLive ? null : 'Offline'),
          ],
          if (recommended.isNotEmpty) ...[
            section('RECOMMENDED'),
            for (final c in recommended) _row(c, null),
          ],
        ],
      ),
    );
  }

  /// [subtitle] overrides the category line (an offline follow says so).
  Widget _row(KickChannelStatus c, String? subtitle) {
    final name = c.name ?? c.slug;
    final current = c.slug == currentSlug?.toLowerCase();
    final category = c.live?.category;
    return Tooltip(
      message: category == null ? name : '$name · $category',
      child: InkWell(
        onTap: current ? null : () => onSelectChannel(c.slug),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: expanded ? 16 : 12,
            vertical: 8,
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: _surface,
                backgroundImage: c.avatarUrl != null
                    ? NetworkImage(c.avatarUrl!)
                    : null,
                child: c.avatarUrl == null
                    ? Text(
                        name.characters.first.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      )
                    : null,
              ),
              if (expanded) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        subtitle ?? category ?? 'Live',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                if (c.isLive) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.circle, size: 8, color: _green),
                  if (c.live?.viewerCount case final n?) ...[
                    const SizedBox(width: 6),
                    Text(
                      _viewers(n),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
