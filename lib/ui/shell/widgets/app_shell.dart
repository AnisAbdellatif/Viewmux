import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../domain/models/app_tab.dart';
import '../../../domain/models/kick_account.dart';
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
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      // Pre-warm Kick feeds when the user follows channels or already has a
      // restored session so opening the Kick home tab does not cold-start them.
      if (ref.read(preferencesProvider).kickFollows.isNotEmpty) {
        ref.read(followedChannelsProvider);
      }
      if (ref.read(kickAuthProvider).value != null) {
        ref.read(followedChannelsProvider);
        ref.read(recommendedChannelsProvider);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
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
      // Silence now, from here: the controller reading a player provider that
      // itself listens to the tabs is a circular dependency.
      for (final id in closed) {
        if (ref.read(fvpPlayerProvider(id).exists)) {
          ref.read(fvpPlayerProvider(id)).pause();
        }
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final tabs = ref.read(tabsProvider.notifier);
        for (final id in closed) {
          tabs.release(id, ref.invalidate);
        }
      });
    });

    ref.listen<AsyncValue<KickAccount?>>(kickAuthProvider, (_, next) {
      if (next.value != null) {
        ref.read(followedChannelsProvider);
        ref.read(recommendedChannelsProvider);
      }
    });

    final active = ref.watch(tabsProvider.select((state) => state.active));
    final fullscreen = ref.watch(fullscreenProvider);

    final tabs = ref.read(tabsProvider.notifier);
    // Cmd on macOS, Ctrl elsewhere, like a browser.
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    SingleActivator cmd(LogicalKeyboardKey key) =>
        SingleActivator(key, meta: mac, control: !mac);

    return CallbackShortcuts(
      bindings: {
        cmd(LogicalKeyboardKey.keyT): tabs.open,
        cmd(LogicalKeyboardKey.keyW): () => tabs.close(active.id),
        cmd(LogicalKeyboardKey.comma): tabs.openSettings,
        const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
            tabs.cycle(1),
        const SingleActivator(
          LogicalKeyboardKey.tab,
          control: true,
          shift: true,
        ): () =>
            tabs.cycle(-1),
      },
      child: Scaffold(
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
      ),
    );
  }
}
