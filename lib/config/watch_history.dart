import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'preferences.dart';

/// Fraction at which a video counts as watched: close enough to the end that
/// the credits do not leave it unwatched. Shared by both progress sources.
const watchedFraction = 0.95;

/// How far into a YouTube video this viewer got, measured by Viewmux's own
/// player. This is the half YouTube never hears about, since playback here
/// does not go through its player; the account's own progress is
/// `youtubeProgressProvider`.
final class WatchProgress {
  const WatchProgress({
    required this.position,
    required this.duration,
    required this.at,
  });

  final Duration position;
  final Duration duration;

  /// When it was last updated; the oldest entries go first at the cap.
  final DateTime at;

  double get fraction => duration <= Duration.zero
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

  /// Close enough to the end that the credits do not count as unwatched.
  bool get watched => fraction >= watchedFraction;
}

/// One preference, `youtube.watchProgress`: a JSON map of video id to
/// `[positionMs, durationMs, atMs]`. Kept apart from [Preferences] so that
/// writing it every few seconds does not rebuild everything that watches them.
final watchHistoryProvider =
    NotifierProvider<WatchHistoryController, Map<String, WatchProgress>>(
      WatchHistoryController.new,
    );

final class WatchHistoryController
    extends Notifier<Map<String, WatchProgress>> {
  static const capacity = 500;

  /// Position moves five times a second; a stored answer this close to the last
  /// one is not worth a write.
  static const step = Duration(seconds: 5);

  @override
  Map<String, WatchProgress> build() =>
      decode(ref.watch(sharedPreferencesProvider).getString(_key));

  static const _key = PreferenceKeys.watchProgress;

  /// [force] is for the moments that end a stretch of watching (paused, ended),
  /// which must be kept however little changed.
  void record(
    String id,
    Duration position,
    Duration duration, {
    bool force = false,
  }) {
    if (duration <= Duration.zero) return;
    final before = state[id];
    if (before != null && before.position == position) return;
    if (!force) {
      // An open is not watching: skip the first seconds of a new video, and any
      // update that has not moved far enough to matter.
      if (before == null && position < step) return;
      if (before != null && (position - before.position).abs() < step) return;
    }
    final next = {
      ...state,
      id: WatchProgress(
        position: position,
        duration: duration,
        at: DateTime.now(),
      ),
    };
    if (next.length > capacity) {
      final oldest = next.entries.toList()
        ..sort((a, b) => a.value.at.compareTo(b.value.at));
      for (final entry in oldest.take(next.length - capacity)) {
        next.remove(entry.key);
      }
    }
    state = next;
    unawaited(
      ref.read(sharedPreferencesProvider).setString(_key, encode(next)),
    );
  }

  static String encode(Map<String, WatchProgress> history) => jsonEncode({
    for (final MapEntry(:key, :value) in history.entries)
      key: [
        value.position.inMilliseconds,
        value.duration.inMilliseconds,
        value.at.millisecondsSinceEpoch,
      ],
  });

  /// A damaged value costs the entries that do not parse, not the history.
  static Map<String, WatchProgress> decode(String? stored) {
    if (stored == null) return const {};
    try {
      final json = jsonDecode(stored);
      if (json is! Map<String, Object?>) return const {};
      final result = <String, WatchProgress>{};
      for (final MapEntry(:key, :value) in json.entries) {
        if (value case [final int p, final int d, final int a]) {
          result[key] = WatchProgress(
            position: Duration(milliseconds: p),
            duration: Duration(milliseconds: d),
            at: DateTime.fromMillisecondsSinceEpoch(a),
          );
        }
      }
      return result;
    } on FormatException {
      return const {};
    }
  }
}
