/// Domain models for Kick gamification: global viewer level and daily-reward streak.
/// Pure Dart: web-safe, no platform dependencies.
library;

/// The viewer's global Kick level.
final class KickLevel {
  const KickLevel({
    required this.level,
    required this.progressXp,
    required this.xpToNextLevel,
    this.badgeUrl,
  });

  final int level;
  final int progressXp;
  final int xpToNextLevel;
  final String? badgeUrl;

  /// 0..1 towards the next level, computed the way kick.com does; 0 when Kick reports no XP either way.
  double get progress {
    final total = progressXp + xpToNextLevel;
    if (total <= 0) return 0.0;
    return (progressXp / total).clamp(0.0, 1.0);
  }

  /// kicksdk's map: `{level, progress_xp, xp_to_next_level, badge_image}`. Null when `level` is not a number.
  /// Numbers are `num` (use `.toInt()`); missing XP counts as 0.
  static KickLevel? fromJson(Map<String, Object?> json) {
    final rawLevel = json['level'];
    if (rawLevel is! num) return null;
    final progressXp = (json['progress_xp'] as num?)?.toInt() ?? 0;
    final xpToNextLevel = (json['xp_to_next_level'] as num?)?.toInt() ?? 0;
    final badgeUrl = json['badge_image'] as String?;
    return KickLevel(
      level: rawLevel.toInt(),
      progressXp: progressXp,
      xpToNextLevel: xpToNextLevel,
      badgeUrl: badgeUrl,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickLevel &&
          level == other.level &&
          progressXp == other.progressXp &&
          xpToNextLevel == other.xpToNextLevel &&
          badgeUrl == other.badgeUrl;

  @override
  int get hashCode => Object.hash(level, progressXp, xpToNextLevel, badgeUrl);
}

/// What one day of the streak window shows.
enum KickStreakDayStatus { claimed, recharged, pending, future }

/// The daily-reward streak.
final class KickStreak {
  const KickStreak({
    required this.current,
    required this.days,
    required this.recharges,
    required this.canRecharge,
  });

  final int current;

  /// The window, oldest first; `number` is Kick's day number in the streak.
  final List<({int number, KickStreakDayStatus status})> days;
  final int recharges;
  final bool canRecharge;

  /// Days shown, as kick.com does.
  static const windowSize = 7;

  /// kicksdk's map: `{current_streak, cells: [{streak_number, status}], recharges, can_recharge}`.
  /// Unknown statuses read as `future`. Cells beyond [windowSize] are dropped from the front (keep the newest 7).
  /// Fewer than [windowSize] cells are padded with `future` days numbered after the last
  /// (after 0 when there are none), the way kick.com pads its window.
  static KickStreak fromJson(Map<String, Object?> json) {
    final current = (json['current_streak'] as num?)?.toInt() ?? 0;
    final recharges = (json['recharges'] as num?)?.toInt() ?? 0;
    final canRecharge = json['can_recharge'] as bool? ?? false;

    var cells = <({int number, KickStreakDayStatus status})>[];
    if (json['cells'] is List) {
      for (final item in json['cells']! as List<Object?>) {
        if (item is Map) {
          final map = item.cast<String, Object?>();
          final number = (map['streak_number'] as num?)?.toInt() ?? 0;
          final status = switch (map['status']) {
            'claimed' => KickStreakDayStatus.claimed,
            'recharged' => KickStreakDayStatus.recharged,
            'pending' => KickStreakDayStatus.pending,
            'future' => KickStreakDayStatus.future,
            _ => KickStreakDayStatus.future,
          };
          cells.add((number: number, status: status));
        }
      }
    }

    if (cells.length > windowSize) {
      cells = cells.sublist(cells.length - windowSize);
    }

    if (cells.length < windowSize) {
      final lastNumber = cells.isNotEmpty ? cells.last.number : 0;
      final needed = windowSize - cells.length;
      for (var i = 1; i <= needed; i++) {
        cells.add((
          number: lastNumber + i,
          status: KickStreakDayStatus.future,
        ));
      }
    }

    return KickStreak(
      current: current,
      days: List.unmodifiable(cells),
      recharges: recharges,
      canRecharge: canRecharge,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickStreak &&
          current == other.current &&
          recharges == other.recharges &&
          canRecharge == other.canRecharge &&
          _listEquals(days, other.days);

  @override
  int get hashCode => Object.hash(
        current,
        recharges,
        canRecharge,
        Object.hashAll(days),
      );

  static bool _listEquals(
    List<({int number, KickStreakDayStatus status})> a,
    List<({int number, KickStreakDayStatus status})> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
