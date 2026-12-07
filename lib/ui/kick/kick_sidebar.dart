import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_follow.dart';
import 'kick_data.dart';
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

/// Which list headings the viewer folded away. Held above the channel view,
/// like [sidebarExpandedProvider], so a channel jump keeps it.
final class SidebarFolded extends Notifier<Set<String>> {
  @override
  // Offline channels start hidden; the viewer can turn them back on.
  Set<String> build() => const {'hideOffline'};
  void toggle(String id) =>
      state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};
}

final sidebarFoldedProvider = NotifierProvider<SidebarFolded, Set<String>>(
  SidebarFolded.new,
);

/// kick.com's left rail: navigation, the channels the viewer follows (live
/// first) and the recommended ones. Data and navigation come in as arguments,
/// so the desktop and the browser draw the same rail from their own sources.
///
/// [expanded] false collapses it to avatars only (follows, then recommended).
class KickSidebar extends ConsumerWidget {
  const KickSidebar({
    required this.expanded,
    required this.followed,
    required this.recommended,
    required this.followedHeading,
    required this.emptyFollowedLabel,
    required this.onSelect,
    this.onHome,
    this.onRefresh,
    this.onOpenInNewTab,
    this.currentSlug,
    this.loadingFollowed = false,
    this.refreshing = false,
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

  /// Called once a minute while the rail is on screen (Kick's viewer counts
  /// move about that often); null leaves the lists as they were fetched.
  final VoidCallback? onRefresh;

  /// Offered in a row's right-click menu; null leaves the menu out.
  final ValueChanged<String>? onOpenInNewTab;

  /// Slug of the current channel page (live or offline), not the owner of a
  /// VOD; its row does nothing when tapped.
  final String? currentSlug;
  final bool loadingFollowed;

  /// True while a refresh of the sidebar lists is in flight; disables the
  /// manual refresh button and shows a spinner in its place.
  final bool refreshing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only the labelled (expanded) rail can fold; the avatar rail has no heading to unfold with.
    final folded = expanded
        ? ref.watch(sidebarFoldedProvider)
        : const <String>{};
    final followedSlugs = {for (final c in followed) c.slug.toLowerCase()};
    // Recommendations never repeat a channel that is already followed.
    final recs = [
      for (final c in recommended)
        if (!followedSlugs.contains(c.slug.toLowerCase())) c,
    ];
    // Shares the fold set: it is the same kind of remembered sidebar view choice.
    final hideOffline = ref
        .watch(sidebarFoldedProvider)
        .contains('hideOffline');
    // Offline channels sort by their last broadcast; skipped while hidden.
    final showFollowed = !folded.contains('followed');
    final lastLive = <String, DateTime>{
      if (showFollowed && !hideOffline)
        for (final c in followed)
          if (!c.isLive) c.slug: ?ref.watch(kickLastLiveProvider(c.slug)).value,
    };
    final sorted = [if (showFollowed) ...followed]
      ..sort((a, b) {
        if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
        if (!a.isLive) {
          final ta = lastLive[a.slug], tb = lastLive[b.slug];
          if (ta != tb) {
            if (ta == null) return 1;
            if (tb == null) return -1;
            return tb.compareTo(ta);
          }
        }
        final byViewers = (b.live?.viewerCount ?? 0).compareTo(
          a.live?.viewerCount ?? 0,
        );
        return byViewers != 0
            ? byViewers
            : (a.name ?? a.slug).compareTo(b.name ?? b.slug);
      });
    final visibleFollowed = hideOffline
        ? sorted.where((c) => c.isLive).toList()
        : sorted;
    return _Poller(
      onRefresh: onRefresh,
      builder: (manualRefresh) => Container(
        width: expanded ? 256 : 56,
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: kickLine)),
        ),
        child: CustomScrollView(
          primary: false,
          slivers: [
            SliverList.list(
              children: [
                if (expanded)
                  Row(
                    children: [
                      Expanded(
                        child: _NavRow(
                          icon: Icons.home_outlined,
                          label: 'Home',
                          expanded: true,
                          onTap: onHome,
                        ),
                      ),
                      if (manualRefresh != null)
                        _RefreshIconButton(
                          refreshing: refreshing,
                          onPressed: manualRefresh,
                        ),
                    ],
                  )
                else ...[
                  _NavRow(
                    icon: Icons.home_outlined,
                    label: 'Home',
                    expanded: false,
                    onTap: onHome,
                  ),
                  if (manualRefresh != null)
                    _RefreshNavRow(
                      refreshing: refreshing,
                      onPressed: manualRefresh,
                    ),
                ],
                const Divider(color: kickLine),
                if (expanded)
                  _Heading(
                    followedHeading,
                    folded: folded.contains('followed'),
                    id: 'followed',
                  ),
                if (expanded && sorted.isNotEmpty)
                  InkWell(
                    onTap: () => ref
                        .read(sidebarFoldedProvider.notifier)
                        .toggle('hideOffline'),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16, right: 8),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Hide offline channels',
                              style: TextStyle(color: kickMuted, fontSize: 12),
                            ),
                          ),
                          Transform.scale(
                            scale: 0.7,
                            child: Switch(
                              value: hideOffline,
                              onChanged: (_) => ref
                                  .read(sidebarFoldedProvider.notifier)
                                  .toggle('hideOffline'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (showFollowed && sorted.isEmpty && loadingFollowed)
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
                else if (showFollowed && sorted.isEmpty)
                  _NavRow(
                    icon: Icons.person_outline,
                    label: emptyFollowedLabel,
                    expanded: expanded,
                  ),
              ],
            ),
            SliverList.builder(
              itemCount: visibleFollowed.length,
              itemBuilder: (_, i) => _ChannelRow(visibleFollowed[i], this),
            ),
            if (recs.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: expanded
                    ? _Heading(
                        'RECOMMENDED',
                        folded: folded.contains('recommended'),
                        id: 'recommended',
                      )
                    : const Divider(color: kickLine),
              ),
              if (!folded.contains('recommended'))
                SliverList.builder(
                  itemCount: recs.length,
                  itemBuilder: (_, i) => _ChannelRow(recs[i], this),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Calls [onRefresh] every minute while mounted, so the timer lives exactly as
/// long as the rail is visible (only the active tab is mounted).
class _Poller extends StatefulWidget {
  const _Poller({required this.onRefresh, required this.builder});
  final VoidCallback? onRefresh;
  final Widget Function(VoidCallback? manualRefresh) builder;

  @override
  State<_Poller> createState() => _PollerState();
}

class _PollerState extends State<_Poller> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(_Poller oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.onRefresh == null) != (widget.onRefresh == null)) {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = widget.onRefresh == null
        ? null
        : Timer.periodic(
            const Duration(minutes: 1),
            (_) => widget.onRefresh?.call(),
          );
  }

  void _manualRefresh() {
    _startTimer();
    widget.onRefresh?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(widget.onRefresh == null ? null : _manualRefresh);
}

class _RefreshIconButton extends StatelessWidget {
  const _RefreshIconButton({
    required this.refreshing,
    required this.onPressed,
  });

  final bool refreshing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: IconButton(
      tooltip: refreshing ? 'Refreshing…' : 'Refresh channels',
      onPressed: refreshing ? null : onPressed,
      icon: refreshing
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh, size: 18, color: kickMuted),
    ),
  );
}

class _RefreshNavRow extends StatelessWidget {
  const _RefreshNavRow({required this.refreshing, required this.onPressed});

  final bool refreshing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: refreshing ? 'Refreshing…' : 'Refresh channels',
    child: InkWell(
      onTap: refreshing ? null : onPressed,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            SizedBox(
              width: 55,
              child: refreshing
                  ? const Center(
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : const Icon(Icons.refresh, size: 21),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Heading extends ConsumerWidget {
  const _Heading(this.text, {required this.id, required this.folded});
  final String text;
  final String id;
  final bool folded;

  @override
  Widget build(BuildContext context, WidgetRef ref) => InkWell(
    onTap: () => ref.read(sidebarFoldedProvider.notifier).toggle(id),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: kickMuted,
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
            ),
          ),
          Icon(
            folded ? Icons.expand_more : Icons.expand_less,
            size: 18,
            color: kickMuted,
          ),
        ],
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
      child: GestureDetector(
        onSecondaryTapUp: bar.onOpenInNewTab == null
            ? null
            : (d) async {
                final choice = await showMenu<bool>(
                  context: context,
                  position: RelativeRect.fromLTRB(
                    d.globalPosition.dx,
                    d.globalPosition.dy,
                    d.globalPosition.dx,
                    d.globalPosition.dy,
                  ),
                  items: const [
                    PopupMenuItem(value: true, child: Text('Open in new tab')),
                  ],
                );
                if (choice ?? false) bar.onOpenInNewTab!(channel.slug);
              },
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
                      : ResizeImage(
                          NetworkImage(channel.avatarUrl!),
                          width: 96,
                        ),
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
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          channel.isLive
                              ? (live?.category ?? 'Live')
                              : 'Offline',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kickMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (channel.isLive) ...[
                    const Icon(Icons.circle, size: 8, color: kickGreen),
                    if (live?.viewerCount case final n?) ...[
                      const SizedBox(width: 6),
                      Text(
                        compactCount(n),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
