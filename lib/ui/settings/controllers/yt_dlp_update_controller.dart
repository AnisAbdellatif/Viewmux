import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/services/yt_dlp_updater.dart';
import '../../../domain/models/playback_event.dart';
import 'tool_update_state.dart';

/// Checks at launch (the listener at the app root keeps this alive), every
/// [toolCheckInterval] after that, and on demand from Settings. A failed check
/// is silent: being offline is not worth a prompt.
/// How often a long-running session looks for a newer tool. A stale yt-dlp
/// fails quietly, so waiting for the next launch is too long; a release feed
/// does not mind a request every few hours.
const toolCheckInterval = Duration(hours: 6);

final class YtDlpUpdateController extends Notifier<ToolUpdateState> {
  @override
  ToolUpdateState build() {
    // `build` may not set state, so the first check starts after it returns.
    Future.microtask(check);
    final timer = Timer.periodic(toolCheckInterval, (_) => check());
    ref.onDispose(timer.cancel);
    return const ToolUpdateState();
  }

  Future<void> check() async {
    if (state.phase == ToolUpdatePhase.checking ||
        state.phase == ToolUpdatePhase.installing) {
      return;
    }
    state = state.copyWith(phase: ToolUpdatePhase.checking);
    try {
      final binary = ref.read(ytDlpServiceProvider).executable;
      final installed = binary == null
          ? null
          : await YtDlpUpdater.versionOf(binary);
      final latest = await ref.read(ytDlpUpdaterProvider).latestVersion();
      if (!ref.mounted) return;
      final outdated =
          installed == null ||
          YtDlpUpdater.isNewer(latest, installed) ||
          ref.read(ytDlpUpdaterProvider).usesLegacyLayout;
      state = ToolUpdateState(
        phase: outdated ? ToolUpdatePhase.available : ToolUpdatePhase.upToDate,
        installed: installed,
        latest: latest,
      );
    } on Exception catch (e) {
      if (!ref.mounted) return;
      ref
          .read(playbackLogProvider)
          .record(null, PlaybackEvent.ytDlpCheckFailed);
      state = ToolUpdateState(
        phase: ToolUpdatePhase.failed,
        installed: state.installed,
        error: e is YtDlpUpdateException ? e.message : '$e',
      );
    }
  }

  Future<void> install() async {
    final latest = state.latest;
    if (latest == null || state.phase == ToolUpdatePhase.installing) return;
    state = state.copyWith(phase: ToolUpdatePhase.installing);
    try {
      await ref
          .read(ytDlpUpdaterProvider)
          .install(
            latest,
            onProgress: (p) {
              if (ref.mounted) state = state.copyWith(progress: p);
            },
          );
      if (!ref.mounted) return;
      // The service caches the path it found; rebuilding it picks up the new copy.
      ref.invalidate(ytDlpServiceProvider);
      ref.read(playbackLogProvider).record(null, PlaybackEvent.ytDlpUpdated);
      state = ToolUpdateState(
        phase: ToolUpdatePhase.upToDate,
        installed: latest,
        latest: latest,
      );
    } on Exception catch (e) {
      if (!ref.mounted) return;
      ref
          .read(playbackLogProvider)
          .record(null, PlaybackEvent.ytDlpUpdateFailed);
      state = ToolUpdateState(
        phase: ToolUpdatePhase.failed,
        installed: state.installed,
        latest: latest,
        error: e is YtDlpUpdateException ? e.message : '$e',
      );
    }
  }
}

final ytDlpUpdateProvider =
    NotifierProvider<YtDlpUpdateController, ToolUpdateState>(
      YtDlpUpdateController.new,
    );
