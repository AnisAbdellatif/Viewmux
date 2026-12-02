import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

/// Owns the OS window's fullscreen state.
///
/// The window is the source of truth rather than a flag in the view model:
/// the viewer can leave fullscreen by ways the app never hears about directly
/// — the title bar, a window manager shortcut, another app taking over — and
/// a private bool would drift out of sync, leaving the chrome hidden over a
/// windowed video.
final class WindowService {
  final _fullscreen = ValueNotifier<bool>(false);
  Window? _window;
  ListenerId? _listener;

  /// Whether a real OS window exists to make fullscreen. Elsewhere the app
  /// still hides its chrome, it just cannot resize the window.
  bool get isSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  ValueListenable<bool> get fullscreen => _fullscreen;

  /// Run in `main` before `runApp`. window_manager 0.7 has no setup step of its
  /// own (it is built on nativeapi), so this only finds the app's window and
  /// starts listening to it.
  Future<void> initialize() async {
    if (_window != null || !isSupported) return;
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    _window = window;
    _fullscreen.value = window.isFullScreen;
    _listener = window.addListener((event) {
      switch (event) {
        case WindowEnteredFullScreenEvent():
          _fullscreen.value = true;
        case WindowExitedFullScreenEvent():
          _fullscreen.value = false;
        default:
      }
    });
  }

  Future<void> setFullscreen(bool value) async {
    final window = _window;
    if (window == null) {
      _fullscreen.value = value;
      return;
    }
    window.isFullScreen = value;
    // The listener normally publishes this, but events are not guaranteed on
    // every platform, so settle the value here too.
    _fullscreen.value = value;
  }

  Future<void> toggle() => setFullscreen(!_fullscreen.value);

  void dispose() {
    if (_listener case final id?) _window?.removeListener(id);
    _fullscreen.dispose();
  }
}
