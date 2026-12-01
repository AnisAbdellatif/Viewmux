import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/app_tab.dart';
import '../../chat/controllers/kick_chat_controller.dart';
import '../../comments/controllers/comments_panel_controller.dart';
import '../../player/controllers/controls_controller.dart';
import '../../player/controllers/playback_controller.dart';
import '../../player/controllers/stats_controller.dart';
import '../../player/controllers/video_loader.dart';
import 'navigation_controller.dart';

/// The open tabs and which one is showing.
///
/// A player tab carries nothing but its id and kind: the loaded video, the
/// player and the title already live in providers keyed by that id, so
/// duplicating any of it here would only create something to keep in sync.
final class TabsState {
  const TabsState({required this.tabs, required this.activeId});

  final List<AppTab> tabs;
  final int activeId;

  AppTab get active => tabs.firstWhere((tab) => tab.id == activeId);

  /// The settings tab, if one is open. There is never more than one.
  AppTab? get settings =>
      tabs.where((tab) => tab.kind == TabKind.settings).firstOrNull;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TabsState &&
          activeId == other.activeId &&
          listEquals(tabs, other.tabs);

  @override
  int get hashCode => Object.hash(activeId, Object.hashAll(tabs));
}

/// Opens, selects and closes tabs, and owns the invariant that one is always
/// open: closing the last tab immediately opens a fresh one.
final class TabsController extends Notifier<TabsState> {
  int _nextId = 0;

  @override
  TabsState build() {
    final first = AppTab.player(_nextId++);
    // A tab off screen is read lightly; see FvpPlayer.background. Settings has
    // no player, and a closed tab has left the list, so neither is touched.
    listenSelf((_, next) {
      for (final tab in next.tabs) {
        if (tab.isPlayer) {
          ref.read(fvpPlayerProvider(tab.id)).background =
              tab.id != next.activeId;
        }
      }
    });
    return TabsState(tabs: [first], activeId: first.id);
  }

  void open() => _append(AppTab.player(_nextId++));

  /// Settings is a singleton: a second press is a request to go back to the
  /// one already open, not to open another.
  void openSettings() {
    final existing = state.settings;
    if (existing != null) {
      select(existing.id);
      return;
    }
    _append(AppTab.settings(_nextId++));
  }

  /// Switching tabs does not touch playback: a backgrounded tab keeps
  /// streaming, the way a browser tab does. Its texture simply stops being
  /// painted. The tab strip marks whichever tabs are making sound, and each
  /// can be muted from there.
  void select(int id) {
    if (id == state.activeId || !state.tabs.any((tab) => tab.id == id)) return;
    state = TabsState(tabs: state.tabs, activeId: id);
  }

  void close(int id) {
    final index = state.tabs.indexWhere((tab) => tab.id == id);
    if (index < 0) return;
    final closed = state.tabs[index];
    final wasActive = id == state.activeId;
    final remaining = [...state.tabs]..removeAt(index);

    // Silence it now; its native resources are freed by [release] once the
    // view has actually gone.
    if (closed.isPlayer) _pause(id);

    if (remaining.isEmpty) {
      // A window with no tabs has nothing to show and no way back, so the last
      // close is really a "start over" — and starting over means a player.
      final replacement = AppTab.player(_nextId++);
      state = TabsState(tabs: [replacement], activeId: replacement.id);
      return;
    }

    // Browser behaviour: fall through to the tab on the right, or the last one.
    final activeId = wasActive
        ? remaining[math.min(index, remaining.length - 1)].id
        : state.activeId;
    state = TabsState(tabs: remaining, activeId: activeId);
  }

  /// Moves a tab, as dragging one along the strip does in a browser.
  ///
  /// [newIndex] is the destination with the dragged tab already lifted out —
  /// `onReorderItem`'s convention, which is why there is no off-by-one
  /// correction here. The older `onReorder` needed one.
  ///
  /// Dragging also selects, which is what browsers do: the press that starts
  /// the drag is the same press that would have activated the tab.
  void reorder(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= state.tabs.length) return;
    if (newIndex == oldIndex) return;

    final tabs = [...state.tabs];
    final moved = tabs.removeAt(oldIndex);
    tabs.insert(newIndex.clamp(0, tabs.length), moved);
    state = TabsState(tabs: tabs, activeId: moved.id);
  }

  void _append(AppTab tab) {
    state = TabsState(tabs: [...state.tabs, tab], activeId: tab.id);
  }

  /// Stops a tab that is going away. Its native resources are freed later, by
  /// [release], so without this its audio would outlive the close by a frame.
  void _pause(int id) => ref.read(fvpPlayerProvider(id)).pause();

  /// Frees a closed player tab's state. libmdk holds native resources, so these
  /// providers have to be invalidated explicitly — listeners before what they
  /// listen to: the chat session before the playback it follows, playback
  /// before the player. A provider invalidated while something still listens
  /// is queued for a rebuild rather than simply freed.
  ///
  /// Called by the shell *after* the frame that removed the tab's view.
  /// Invalidating while those widgets are still subscribed would not free
  /// anything — Riverpod would simply rebuild the providers, handing the
  /// closed tab a brand new libmdk player that nothing would ever dispose.
  /// The same goes for anything that reads them afterwards, which is why
  /// `VideoLoader` checks before touching the player.
  void release(int id) {
    ref.invalidate(navigationProvider(id));
    ref.invalidate(controlsPinnedProvider(id));
    ref.invalidate(commentsPanelProvider(id));
    ref.invalidate(statsVisibleProvider(id));
    ref.invalidate(kickChatProvider(id));
    ref.invalidate(playbackProvider(id));
    ref.invalidate(videoLoaderProvider(id));
    ref.invalidate(fvpPlayerProvider(id));
  }
}

final tabsProvider = NotifierProvider<TabsController, TabsState>(
  TabsController.new,
);
