import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/tab_route.dart';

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
  TabNavigation build() =>
      const TabNavigation(stack: [HomeRoute()], index: 0);

  void go(TabRoute route) {
    if (route == state.current) return;
    // Anything ahead of the cursor is a future the viewer has just replaced.
    final stack = [...state.stack.take(state.index + 1), route];
    state = TabNavigation(stack: stack, index: stack.length - 1);
    _pauseIfLeavingWatch(route);
  }

  void back() {
    if (!state.canGoBack) return;
    final index = state.index - 1;
    state = TabNavigation(stack: state.stack, index: index);
    _pauseIfLeavingWatch(state.stack[index]);
  }

  void forward() {
    if (!state.canGoForward) return;
    final index = state.index + 1;
    state = TabNavigation(stack: state.stack, index: index);
    _pauseIfLeavingWatch(state.stack[index]);
  }

  /// Navigating away from a video stops it. Tabs stream in parallel because a
  /// background *tab* is still a place you are; a video you have navigated
  /// away from inside a tab is not, and audio from it would have no visible
  /// source anywhere.
  void _pauseIfLeavingWatch(TabRoute destination) {
    if (destination is WatchRoute) return;
    ref.read(fvpPlayerProvider(tabId)).pause();
  }
}

final navigationProvider =
    NotifierProvider.family<NavigationController, TabNavigation, int>(
      NavigationController.new,
    );
