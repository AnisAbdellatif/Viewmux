import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/services/managed_browser_service.dart';
import 'managed_browser_controller.dart';
import 'tool_update_state.dart';
import 'yt_dlp_update_controller.dart' show toolCheckInterval;

/// Keeps the managed LibreWolf current, on the same schedule as yt-dlp. Only
/// the copy Viewmux downloaded is ever checked: a browser the viewer installed
/// themselves is theirs to update, and until one is downloaded there is
/// nothing to look at. The profile is not touched by an update, so a sign-in
/// survives it.
final class LibreWolfUpdateController extends Notifier<ToolUpdateState> {
  @override
  ToolUpdateState build() {
    Future.microtask(check);
    final timer = Timer.periodic(toolCheckInterval, (_) => check());
    ref.onDispose(timer.cancel);
    return const ToolUpdateState();
  }

  ManagedBrowserService get _browser => ref.read(managedBrowserServiceProvider);

  Future<void> check() async {
    if (state.phase == ToolUpdatePhase.checking ||
        state.phase == ToolUpdatePhase.installing) {
      return;
    }
    if (!_browser.isManagedInstalled) {
      state = const ToolUpdateState();
      return;
    }
    state = state.copyWith(phase: ToolUpdatePhase.checking);
    try {
      final installed = _browser.installedVersion;
      final latest = await _browser.latestVersion();
      if (!ref.mounted) return;
      state = ToolUpdateState(
        // Tags are not dates, so a different tag is the only comparison there
        // is. An unknown installed version counts as different: one update
        // writes the marker and ends the question.
        phase: installed == latest
            ? ToolUpdatePhase.upToDate
            : ToolUpdatePhase.available,
        installed: installed,
        latest: latest,
      );
    } on BrowserSetupException catch (e) {
      if (!ref.mounted) return;
      state = ToolUpdateState(
        phase: ToolUpdatePhase.failed,
        installed: state.installed,
        error: e.message,
      );
    }
  }

  Future<void> install() async {
    final latest = state.latest;
    if (latest == null || state.phase == ToolUpdatePhase.installing) return;
    state = state.copyWith(phase: ToolUpdatePhase.installing);
    try {
      await _browser.install(onProgress: _onProgress);
      if (!ref.mounted) return;
      ref.invalidate(managedBrowserProvider);
      state = ToolUpdateState(
        phase: ToolUpdatePhase.upToDate,
        installed: _browser.installedVersion ?? latest,
        latest: latest,
      );
    } on Object catch (e) {
      if (!ref.mounted) return;
      state = ToolUpdateState(
        phase: ToolUpdatePhase.failed,
        installed: state.installed,
        latest: latest,
        error: e is BrowserSetupException ? e.message : '$e',
      );
    }
  }

  /// Called per network chunk of a download over 100 MB: only a whole-percent
  /// change is published, or every chunk rebuilds the snackbar and the row.
  void _onProgress(double? progress) {
    final shown = state.progress;
    if (progress != null &&
        shown != null &&
        (progress * 100).round() == (shown * 100).round()) {
      return;
    }
    state = state.copyWith(
      phase: ToolUpdatePhase.installing,
      progress: progress,
    );
  }
}

final libreWolfUpdateProvider =
    NotifierProvider<LibreWolfUpdateController, ToolUpdateState>(
      LibreWolfUpdateController.new,
    );
