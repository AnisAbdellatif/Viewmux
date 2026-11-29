import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';

/// What the managed-browser section is doing and what it should offer next.
final class BrowserSetupState {
  const BrowserSetupState({
    required this.canInstall,
    required this.installed,
    required this.signedIn,
    this.busy = false,
    this.progress,
    this.error,
  });

  /// Whether this platform can set a browser up on its own. Only Windows
  /// can — LibreWolf publishes a portable zip for it and nothing else — so
  /// elsewhere the panel explains instead of offering a button that throws.
  final bool canInstall;

  final bool installed;

  /// A profile with a cookie database exists — as close to "signed in" as can
  /// be told without reading the cookies themselves.
  final bool signedIn;
  final bool busy;

  /// 0–1 while downloading; null while unpacking, which reports nothing.
  final double? progress;
  final String? error;
}

final class ManagedBrowserController extends Notifier<BrowserSetupState> {
  @override
  BrowserSetupState build() => _snapshot();

  BrowserSetupState _snapshot({
    bool busy = false,
    double? progress,
    String? error,
  }) {
    final browser = ref.read(managedBrowserServiceProvider);
    return BrowserSetupState(
      canInstall: browser.canInstall,
      installed: browser.isInstalled,
      signedIn: browser.hasProfile,
      busy: busy,
      progress: progress,
      error: error,
    );
  }

  Future<void> install() async {
    if (state.busy) return;
    state = _snapshot(busy: true);
    try {
      await ref
          .read(managedBrowserServiceProvider)
          .install(onProgress: _onProgress);
      state = _snapshot();
    } on Object catch (error) {
      state = _snapshot(error: '$error');
    }
  }

  /// Called once per network chunk of a download well over 100 MB, which is
  /// thousands of times. Only a whole-percent change is published, and without
  /// a fresh [_snapshot]: that asks the disk whether the browser is installed,
  /// which walks the entire install directory when an older copy is still
  /// there — synchronously, on the UI isolate, per chunk.
  void _onProgress(double? progress) {
    final shown = state.progress;
    if (progress != null &&
        shown != null &&
        (progress * 100).round() == (shown * 100).round()) {
      return;
    }
    state = BrowserSetupState(
      canInstall: state.canInstall,
      installed: state.installed,
      signedIn: state.signedIn,
      busy: true,
      progress: progress,
    );
  }

  /// Opens YouTube in the managed profile. The window is the viewer's to close
  /// when they are done; there is nothing to wait for here.
  Future<void> signIn() async {
    try {
      await ref.read(managedBrowserServiceProvider).openSignIn();
      state = _snapshot();
    } on Object catch (error) {
      state = _snapshot(error: '$error');
    }
  }

  /// Re-reads the profile from disk, so the section notices a sign-in that
  /// happened in the window we opened.
  void refresh() => state = _snapshot();

  Future<void> remove() async {
    if (state.busy) return;
    state = _snapshot(busy: true);
    try {
      await ref.read(managedBrowserServiceProvider).remove();
      state = _snapshot();
    } on Object catch (error) {
      state = _snapshot(error: '$error');
    }
  }
}

final managedBrowserProvider =
    NotifierProvider<ManagedBrowserController, BrowserSetupState>(
      ManagedBrowserController.new,
    );
