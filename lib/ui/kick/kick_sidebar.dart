import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_follow.dart';
import 'kick_theme.dart';

/// The desktop viewer's choice for the rail (null: follow the window width).
/// Held above the channel view, which is rebuilt on every channel jump.
final class SidebarExpanded extends Notifier<bool?> {
  @override
  bool? build() => null;
  void set(bool v) => state = v;
}

final sidebarExpandedProvider = NotifierProvider<SidebarExpanded, bool?>(
  SidebarExpanded.new,
);

/// kick.com's left rail: navigation, the channels the viewer follows (live
/// first) and the recommended ones. Data and navigation come in as arguments,
/// so the desktop and the browser draw the same rail from their own sources.
///
/// [expanded] false collapses it to avatars only (follows, then recommended).
class KickSidebar extends StatelessWidget {
  const KickSidebar({
    required this.expanded,
    required this.followed,
    required this.recommended,
    required this.followedHeading,
    required this.emptyFollowedLabel,
    required this.onSelect,
    this.onHome,
    this.currentSlug,
    this.loadingFollowed = false,
    super.key,
  });

  final bool expanded;
  final List<KickChannelStatus> followed;
  final List<KickChannelStatus> recommended;

  /// Says where the follows come from ("Followed channels", "Viewmux follows").
  final String followedHeading;

  /// Shown instead of the list when there is nothing to list.
  final String emptyFollowedLabel;
  final ValueChanged<String> onSelect;
  final VoidCallback? onHome;

  /// The channel being watched; its row does nothing when tapped.
  final String? currentSlug;
  final bool loadingFollowed;

  @override
  Widget build(BuildContext context) {
    final sorted = [...followed]
      ..sort((a, b) {
        if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
        final byViewers = (b.live?.viewerCount ?? 0).compareTo(
          a.live?.viewerCount ?? 0,
        );
        return byViewers != 0
            ? byViewers
            : (a.name ?? a.slug).compareTo(b.name ?? b.slug);
      });
    return Container(
      width: expanded ? 256 : 56,
      decoration: const BoxDecoration(
        border: Border(right: BorderSide(color: kickLine)),
      ),
      child: ListView(
        primary: false,
        children: [
          _NavRow(
            icon: Icons.home_outlined,
            label: 'Home',
            expanded: expanded,
            onTap: onHome,
          ),
          const Divider(color: kickLine),
          if (expanded) _Heading(followedHeading),
          if (sorted.isEmpty && loadingFollowed)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (sorted.isEmpty)
            _NavRow(
              icon: Icons.person_outline,
              label: emptyFollowedLabel,
              expanded: expanded,
            ),
          for (final c in sorted) _ChannelRow(c, this),
          if (recommended.isNotEmpty) ...[
            if (expanded)
              const _Heading('RECOMMENDED')
            else
              const Divider(color: kickLine),
            for (final c in recommended) _ChannelRow(c, this),
          ],
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    child: Text(
      text,
      style: const TextStyle(
        color: kickMuted,
        fontSize: 11,
        fontWeight: FontWeight.bold,
        letterSpacing: 1,
      ),
    ),
  );
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.label,
    required this.expanded,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final bool expanded;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            SizedBox(width: 55, child: Icon(icon, size: 21)),
            if (expanded) Expanded(child: Text(label)),
          ],
        ),
      ),
    ),
  );
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow(this.channel, this.bar);
  final KickChannelStatus channel;
  final KickSidebar bar;

  @override
  Widget build(BuildContext context) {
    final name = channel.name ?? channel.slug;
    final live = channel.live;
    final current =
        channel.slug.toLowerCase() == bar.currentSlug?.toLowerCase();
    return Tooltip(
      message: '$name${live?.category == null ? '' : ' · ${live!.category}'}',
      child: InkWell(
        onTap: current ? null : () => bar.onSelect(channel.slug),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: kickSurface,
                backgroundImage: channel.avatarUrl == null
                    ? null
                    : NetworkImage(channel.avatarUrl!),
                child: channel.avatarUrl == null
                    ? Text(name.characters.first.toUpperCase())
                    : null,
              ),
              if (bar.expanded) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        channel.isLive ? (live?.category ?? 'Live') : 'Offline',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kickMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (channel.isLive) ...[
                  const Icon(Icons.circle, size: 8, color: kickGreen),
                  if (live?.viewerCount case final n?) ...[
                    const SizedBox(width: 6),
                    Text(compactCount(n), style: const TextStyle(fontSize: 12)),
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
