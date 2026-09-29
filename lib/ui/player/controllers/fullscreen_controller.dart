import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';

/// Mirrors the OS window's fullscreen state.
///
/// The window stays the source of truth: a viewer can leave fullscreen through
/// the title bar or a window manager shortcut, and a flag owned here would
/// drift, leaving the chrome hidden over a windowed video.
final class FullscreenController extends Notifier<bool> {
  @override
  bool build() {
    final windows = ref.watch(windowServiceProvider);
    void sync() => state = windows.fullscreen.value;
    windows.fullscreen.addListener(sync);
    ref.onDispose(() => windows.fullscreen.removeListener(sync));
    return windows.fullscreen.value;
  }

  Future<void> toggle() => ref.read(windowServiceProvider).toggle();

  Future<void> exit() => ref.read(windowServiceProvider).setFullscreen(false);
}

final fullscreenProvider = NotifierProvider<FullscreenController, bool>(
  FullscreenController.new,
);
