import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/app_tab.dart';
import '../../player/controllers/fullscreen_controller.dart';
import '../../player/widgets/playback_log_dialog.dart';
import '../../settings/widgets/settings_view.dart';
import '../controllers/tabs_controller.dart';
import 'tab_strip.dart';
import 'tab_view.dart';

/// The window: a strip of tabs over whichever tab is showing.
///
/// Only the active tab is built. Everything a background tab remembers — its
/// video, position, quality — lives in providers keyed by the tab id, so it
/// survives being off screen without the cost of keeping it mounted.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A closed tab's providers can only be torn down once its view is gone;
    // doing it inside close() would invalidate providers that the still-mounted
    // view is subscribed to, which rebuilds them instead of freeing them.
    ref.listen<TabsState>(tabsProvider, (previous, next) {
      if (previous == null) return;
      final surviving = next.tabs.map((tab) => tab.id).toSet();
      final closed = previous.tabs
          .where((tab) => tab.isPlayer && !surviving.contains(tab.id))
          .map((tab) => tab.id)
          .toList();
      if (closed.isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final tabs = ref.read(tabsProvider.notifier);
        for (final id in closed) {
          tabs.release(id);
        }
      });
    });

    final active = ref.watch(tabsProvider.select((state) => state.active));
    final fullscreen = ref.watch(fullscreenProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (!fullscreen) const TabStrip(),
            Expanded(
              // Keyed by tab so view-local state — the URL text, a scrub in
              // progress, focus — belongs to the tab rather than the slot.
              child: switch (active.kind) {
                TabKind.player => TabView(
                  key: ValueKey(active.id),
                  tabId: active.id,
                ),
                TabKind.settings => SettingsView(key: ValueKey(active.id)),
                TabKind.appLogs => AppLogsView(key: ValueKey(active.id)),
              },
            ),
          ],
        ),
      ),
    );
  }
}
