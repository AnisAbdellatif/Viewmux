import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/tab_route.dart';
import '../../player/controllers/video_loader.dart';

/// One tab's history, as a browser keeps it: a stack plus a cursor, where
/// navigating from anywhere but the end discards what was ahead.
final class TabNavigation {
  const TabNavigation({required this.stack, required this.index});

  final List<TabRoute> stack;
  final int index;

  TabRoute get current => stack[index];
  bool get canGoBack => index > 0;
  bool get canGoForward => index < stack.length - 1;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TabNavigation &&
          index == other.index &&
          listEquals(stack, other.stack);

  @override
  int get hashCode => Object.hash(index, Object.hashAll(stack));
}

final class NavigationController extends Notifier<TabNavigation> {
  /// Riverpod hands a family notifier its argument through the constructor.
  NavigationController(this.tabId);

  final int tabId;

  @override
  TabNavigation build() => const TabNavigation(stack: [HomeRoute()], index: 0);

  void go(TabRoute route) {
    if (route == state.current) return;
    final previous = state.current;
    // Anything ahead of the cursor is a future the viewer has just replaced.
    final stack = [...state.stack.take(state.index + 1), route];
    state = TabNavigation(stack: stack, index: stack.length - 1);
    _pauseIfLeavingWatch(from: previous, to: route);
  }

  void back() {
    if (!state.canGoBack) return;
    final previous = state.current;
    final index = state.index - 1;
    state = TabNavigation(stack: state.stack, index: index);
    _arrive(previous: previous, destination: state.stack[index]);
  }

  void forward() {
    if (!state.canGoForward) return;
    final previous = state.current;
    final index = state.index + 1;
    state = TabNavigation(stack: state.stack, index: index);
    _arrive(previous: previous, destination: state.stack[index]);
  }

  /// Back and forward can land on a watch page for a video the player no
  /// longer holds; the page shows whatever the player has, so without a
  /// reload the route would name one video while another plays under it.
  void _arrive({required TabRoute previous, required TabRoute destination}) {
    _pauseIfLeavingWatch(from: previous, to: destination);
    if (destination is! WatchRoute) return;
    final loader = ref.read(videoLoaderProvider(tabId).notifier);
    if (ref.read(videoLoaderProvider(tabId)).value?.ref == destination.media) {
      // Already playing it; a resolve started since then is what the viewer
      // just backed out of.
      loader.cancel();
      return;
    }
    loader.load(destination.media);
  }

  /// Navigating away from a video stops it. Tabs stream in parallel because a
  /// background *tab* is still a place you are; a video you have navigated
  /// away from inside a tab is not, and audio from it would have no visible
  /// source anywhere.
  void _pauseIfLeavingWatch({required TabRoute from, required TabRoute to}) {
    if (from is! WatchRoute || to is WatchRoute) return;
    if (!ref.read(fvpPlayerProvider(tabId).exists)) return;
    ref.read(fvpPlayerProvider(tabId)).pause();
  }
}

final navigationProvider =
    NotifierProvider.family<NavigationController, TabNavigation, int>(
      NavigationController.new,
    );
