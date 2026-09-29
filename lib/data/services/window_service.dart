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
final class WindowService with WindowListener {
  final _fullscreen = ValueNotifier<bool>(false);
  bool _initialized = false;

  /// Whether a real OS window exists to make fullscreen. Elsewhere the app
  /// still hides its chrome, it just cannot resize the window.
  bool get isSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  ValueListenable<bool> get fullscreen => _fullscreen;

  /// Must run before `runApp`; window_manager sets up its method channel here.
  Future<void> initialize() async {
    if (_initialized || !isSupported) return;
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    _fullscreen.value = await windowManager.isFullScreen();
    _initialized = true;
  }

  Future<void> setFullscreen(bool value) async {
    if (!isSupported) {
      _fullscreen.value = value;
      return;
    }
    await windowManager.setFullScreen(value);
    // The listener callbacks below normally publish this, but they are not
    // guaranteed on every platform, so settle the value here too.
    _fullscreen.value = value;
  }

  Future<void> toggle() => setFullscreen(!_fullscreen.value);

  @override
  void onWindowEnterFullScreen() => _fullscreen.value = true;

  @override
  void onWindowLeaveFullScreen() => _fullscreen.value = false;

  void dispose() {
    if (_initialized) windowManager.removeListener(this);
    _fullscreen.dispose();
  }
}
