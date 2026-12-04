import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/services/yt_dlp_updater.dart';
import '../../../domain/models/playback_event.dart';

enum YtDlpUpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  installing,
  failed,
}

@immutable
final class YtDlpUpdateState {
  const YtDlpUpdateState({
    this.phase = YtDlpUpdatePhase.idle,
    this.installed,
    this.latest,
    this.progress,
    this.error,
  });

  final YtDlpUpdatePhase phase;

  /// Null when no yt-dlp was found at all.
  final String? installed;
  final String? latest;

  /// 0..1 while installing, null when the size is unknown.
  final double? progress;
  final String? error;

  YtDlpUpdateState copyWith({
    YtDlpUpdatePhase? phase,
    String? installed,
    String? latest,
    double? progress,
    String? error,
  }) => YtDlpUpdateState(
    phase: phase ?? this.phase,
    installed: installed ?? this.installed,
    latest: latest ?? this.latest,
    progress: progress,
    error: error,
  );
}

/// Checks once per launch (the listener at the app root keeps this alive) and
/// on demand from Settings — never on a timer. A failed check is silent at
/// launch: being offline is not worth a prompt.
final class YtDlpUpdateController extends Notifier<YtDlpUpdateState> {
  @override
  YtDlpUpdateState build() {
    // `build` may not set state, so the first check starts after it returns.
    Future.microtask(check);
    return const YtDlpUpdateState();
  }

  Future<void> check() async {
    if (state.phase == YtDlpUpdatePhase.checking ||
        state.phase == YtDlpUpdatePhase.installing) {
      return;
    }
    state = state.copyWith(phase: YtDlpUpdatePhase.checking);
    try {
      final binary = ref.read(ytDlpServiceProvider).executable;
      final installed = binary == null
          ? null
          : await YtDlpUpdater.versionOf(binary);
      final latest = await ref.read(ytDlpUpdaterProvider).latestVersion();
      if (!ref.mounted) return;
      final outdated =
          installed == null || YtDlpUpdater.isNewer(latest, installed);
      state = YtDlpUpdateState(
        phase: outdated
            ? YtDlpUpdatePhase.available
            : YtDlpUpdatePhase.upToDate,
        installed: installed,
        latest: latest,
      );
    } on Exception catch (e) {
      if (!ref.mounted) return;
      ref
          .read(playbackLogProvider)
          .record(null, PlaybackEvent.ytDlpCheckFailed);
      state = YtDlpUpdateState(
        phase: YtDlpUpdatePhase.failed,
        installed: state.installed,
        error: e is YtDlpUpdateException ? e.message : '$e',
      );
    }
  }

  Future<void> install() async {
    final latest = state.latest;
    if (latest == null || state.phase == YtDlpUpdatePhase.installing) return;
    state = state.copyWith(phase: YtDlpUpdatePhase.installing);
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
      state = YtDlpUpdateState(
        phase: YtDlpUpdatePhase.upToDate,
        installed: latest,
        latest: latest,
      );
    } on Exception catch (e) {
      if (!ref.mounted) return;
      ref
          .read(playbackLogProvider)
          .record(null, PlaybackEvent.ytDlpUpdateFailed);
      state = YtDlpUpdateState(
        phase: YtDlpUpdatePhase.failed,
        installed: state.installed,
        latest: latest,
        error: e is YtDlpUpdateException ? e.message : '$e',
      );
    }
  }
}

final ytDlpUpdateProvider =
    NotifierProvider<YtDlpUpdateController, YtDlpUpdateState>(
      YtDlpUpdateController.new,
    );
