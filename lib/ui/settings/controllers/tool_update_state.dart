import 'package:flutter/foundation.dart';

/// One tool's update status, shared by the yt-dlp and LibreWolf controllers.
enum ToolUpdatePhase { idle, checking, upToDate, available, installing, failed }

@immutable
final class ToolUpdateState {
  const ToolUpdateState({
    this.phase = ToolUpdatePhase.idle,
    this.installed,
    this.latest,
    this.progress,
    this.error,
  });

  final ToolUpdatePhase phase;

  /// Null when no yt-dlp was found at all.
  final String? installed;
  final String? latest;

  /// 0..1 while installing, null when the size is unknown.
  final double? progress;
  final String? error;

  ToolUpdateState copyWith({
    ToolUpdatePhase? phase,
    String? installed,
    String? latest,
    double? progress,
    String? error,
  }) => ToolUpdateState(
    phase: phase ?? this.phase,
    installed: installed ?? this.installed,
    latest: latest ?? this.latest,
    progress: progress,
    error: error,
  );
}
