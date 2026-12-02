import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/app_tab.dart';
import '../../../domain/models/media_ref.dart';
import '../../../domain/models/tab_route.dart';
import '../../player/controllers/playback_controller.dart';
import '../../resources/widgets/resource_monitor_dialog.dart';
import '../../player/controllers/video_loader.dart';
import '../controllers/navigation_controller.dart';
import '../controllers/tabs_controller.dart';

/// Roughly what the new-tab button occupies, kept out of the width the tabs
/// divide between them.
const _addButtonWidth = 36.0;

/// A comfortable tab, and the narrowest one that still shows a sliver of
/// title beside its close button. The floor is not cosmetic: a tab holds up
/// to a leading icon, a mute button and a close button, which come to 69 px,
/// so anything much tighter makes the title Expanded negative and the row
/// overflows.
const _maxTabWidth = 200.0;
const _minTabWidth = 104.0;

/// How wide each tab may be so that [count] of them fit in [available].
double _tabWidth({required double available, required int count}) {
  if (count <= 0 || !available.isFinite) return _maxTabWidth;
  return (available / count).clamp(_minTabWidth, _maxTabWidth);
}

/// The row of tabs across the top, the button that opens another, and the
/// settings button pinned to the far right.
class TabStrip extends ConsumerWidget {
  const TabStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(tabsProvider);
    final theme = Theme.of(context);

    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Tabs shrink to fit rather than running off the edge.
                  //
                  // They used to keep their natural width and let the strip
                  // scroll, which meant the rightmost tab was clipped by the
                  // viewport — and since the close button is the last thing
                  // in a tab, the clipped part was always the close button.
                  // Browsers narrow their tabs for exactly this reason.
                  final width = _tabWidth(
                    available: constraints.maxWidth - _addButtonWidth,
                    count: tabs.tabs.length,
                  );
                  return Row(
                    children: [
                      // Loose, so the strip is only as wide as its tabs and
                      // the new-tab button trails the last one, as Chromium
                      // places it. Past the point where even the narrowest
                      // tabs no longer fit, it scrolls after all.
                      Flexible(
                        child: ReorderableListView.builder(
                          scrollDirection: Axis.horizontal,
                          shrinkWrap: true,
                          onReorderItem: ref
                              .read(tabsProvider.notifier)
                              .reorder,
                          // On desktop the default handle is a drag-handle
                          // icon drawn over the item — on a tab that sits
                          // across the title. Each tab becomes its own handle
                          // instead, which is how a browser behaves anyway.
                          buildDefaultDragHandles: false,
                          // The lifted tab keeps the strip's own background
                          // rather than the default card, which would look
                          // like a different object mid-drag.
                          proxyDecorator: (child, _, _) =>
                              Material(color: Colors.transparent, child: child),
                          itemCount: tabs.tabs.length,
                          itemBuilder: (context, index) {
                            final tab = tabs.tabs[index];
                            return ReorderableDragStartListener(
                              key: ValueKey(tab.id),
                              index: index,
                              child: switch (tab.kind) {
                                TabKind.player => _PlayerTab(
                                  id: tab.id,
                                  selected: tab.id == tabs.activeId,
                                  width: width,
                                ),
                                TabKind.settings => _SettingsTab(
                                  id: tab.id,
                                  selected: tab.id == tabs.activeId,
                                  width: width,
                                ),
                              },
                            );
                          },
                        ),
                      ),
                      // Outside the reorderable list: it is not a tab, and
                      // being in it would make it draggable and a drop target.
                      const _AddTabButton(),
                    ],
                  );
                },
              ),
            ),
            IconButton(
              iconSize: 18,
              tooltip: 'Resource monitor',
              icon: const Icon(Icons.speed_outlined),
              onPressed: () => toggleResourceMonitor(context),
            ),
            IconButton(
              iconSize: 18,
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: ref.read(tabsProvider.notifier).openSettings,
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

class _AddTabButton extends ConsumerWidget {
  const _AddTabButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: IconButton(
          iconSize: 18,
          visualDensity: VisualDensity.compact,
          tooltip: 'New tab',
          icon: const Icon(Icons.add),
          onPressed: ref.read(tabsProvider.notifier).open,
        ),
      ),
    );
  }
}

class _PlayerTab extends ConsumerWidget {
  const _PlayerTab({
    required this.id,
    required this.selected,
    required this.width,
  });

  final int id;
  final bool selected;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Derived rather than stored: a tab is labelled by where it is. Watching
    // navigation and the loader does not build that tab's player, so an
    // untouched tab still costs nothing native.
    final route = ref.watch(
      navigationProvider(id).select((state) => state.current),
    );
    final resolvedTitle = ref.watch(
      videoLoaderProvider(id).select((state) => state.value?.title),
    );
    final title = switch (route) {
      HomeRoute() => null,
      ProviderHomeRoute(:final site) => switch (site) {
        MediaSite.youtube => 'YouTube',
        MediaSite.kick => 'Kick',
      },
      SearchRoute(:final query) => query,
      // The feed knows the title before the stream resolves; fall back to
      // whatever the loader eventually reports for a pasted link.
      WatchRoute(:final title?) => title,
      WatchRoute() => resolvedTitle,
      KickChannelRoute(:final slug) => slug,
    };
    final loading = ref.watch(
      videoLoaderProvider(id).select((state) => state.isLoading),
    );
    // Only a tab on a watch page has a player worth asking about — watching
    // playbackProvider builds one, and a tab on Home or search results would
    // otherwise get a libmdk player it never uses. Leaving a watch page
    // pauses the video, so nothing audible is missed.
    final watching = route is WatchRoute;
    // Narrowed with select so a background tab ticking its position 5× a
    // second does not rebuild the whole strip.
    final playing =
        watching &&
        ref.watch(playbackProvider(id).select((state) => state.isPlaying));
    final muted =
        watching &&
        ref.watch(playbackProvider(id).select((state) => state.volume == 0));

    return _TabChip(
      id: id,
      selected: selected,
      width: width,
      label: title ?? 'New tab',
      leading: loading
          ? const SizedBox.square(
              dimension: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      // Tabs keep playing in the background, so the strip has to say which
      // ones are audible and let them be silenced without switching first.
      trailing: playing || muted
          ? _ChipButton(
              icon: muted ? Icons.volume_off : Icons.volume_up,
              tooltip: muted ? 'Unmute tab' : 'Mute tab',
              onPressed: ref.read(playbackProvider(id).notifier).toggleMute,
            )
          : null,
    );
  }
}

class _SettingsTab extends StatelessWidget {
  const _SettingsTab({
    required this.id,
    required this.selected,
    required this.width,
  });

  final int id;
  final bool selected;
  final double width;

  @override
  Widget build(BuildContext context) {
    // Deliberately watches nothing: the settings tab has no player, and
    // reading a player tab's providers for it would build one.
    return _TabChip(
      id: id,
      selected: selected,
      width: width,
      label: 'Settings',
      leading: const Icon(Icons.settings_outlined, size: 13),
    );
  }
}

/// The shared shape of a tab: title, optional leading and trailing slots, and
/// the close button.
class _TabChip extends ConsumerWidget {
  const _TabChip({
    required this.id,
    required this.selected,
    required this.width,
    required this.label,
    this.leading,
    this.trailing,
  });

  final int id;
  final bool selected;
  final double width;
  final String label;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.only(left: 4, top: 4),
        child: Material(
          color: selected
              ? theme.colorScheme.surface
              : theme.colorScheme.surfaceContainerHigh,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
          child: InkWell(
            onTap: () => ref.read(tabsProvider.notifier).select(id),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: Row(
                children: [
                  if (leading case final leading?)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: leading,
                    ),
                  // Expanded, not constrained: the tab now has a width of its
                  // own and the title takes whatever the buttons leave, so a
                  // narrow tab ellipsises its title instead of pushing the
                  // close button out past the edge.
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: selected
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  ?trailing,
                  // Always present, including on a lone tab. Closing the last
                  // one is a "start over" — TabsController replaces it with a
                  // fresh player tab — and a button that vanishes when you are
                  // down to one tab reads as a bug, which is how it was
                  // reported.
                  _ChipButton(
                    icon: Icons.close,
                    tooltip: 'Close tab',
                    onPressed: () => ref.read(tabsProvider.notifier).close(id),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChipButton extends StatelessWidget {
  const _ChipButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      iconSize: 14,
      // A tab is 36 px tall and can be as narrow as 92; an IconButton's
      // default 48 px tap target does not fit either way, and two of them
      // beside a title would leave nothing for the title. Sized to the icon
      // instead so both buttons always fit.
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
      visualDensity: VisualDensity.compact,
      tooltip: tooltip,
      icon: Icon(icon),
      onPressed: onPressed,
    );
  }
}
