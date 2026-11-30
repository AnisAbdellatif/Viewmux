/// Kick rewards models for challenges, cards, claims, and levels.
library;

enum KickChallengeStatus {
  inProgress,
  claimable,
  claimed,
  unknown;

  static KickChallengeStatus parse(Object? s) => switch (s) {
    'in_progress' => inProgress,
    'claimable' => claimable,
    'claimed' => claimed,
    _ => unknown,
  };
}

/// A collectible card. Kick gives no name: the name is drawn on the picture.
final class KickRewardCard {
  const KickRewardCard({this.rarity, this.imageUrl});

  final String? rarity;
  final String? imageUrl; // from `card_url`

  /// Null unless [j] is a map with a rarity or a card_url.
  static KickRewardCard? fromJson(Object? j) {
    if (j is! Map) return null;
    final rarity = j['rarity'] as String?;
    final imageUrl = (j['card_url'] ?? j['imageUrl']) as String?;
    if (rarity == null && imageUrl == null) return null;
    return KickRewardCard(rarity: rarity, imageUrl: imageUrl);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickRewardCard &&
          rarity == other.rarity &&
          imageUrl == other.imageUrl;

  @override
  int get hashCode => Object.hash(rarity, imageUrl);
}

final class KickChallenge {
  const KickChallenge({
    required this.id,
    required this.status,
    this.name,
    this.progress,
    this.threshold,
    this.endsAt,
    this.featured = false,
    this.winner,
  });

  final String id;
  final String? name;
  final KickChallengeStatus status;
  final int? progress; // watch minutes so far
  final int? threshold; // watch minutes needed
  final DateTime? endsAt; // DateTime.tryParse(ends_at)?.toUtc()
  final bool featured; // an event case, not the Daily Reward
  final KickRewardCard? winner;

  factory KickChallenge.fromJson(Map<String, Object?> j) {
    final endsAtStr = (j['ends_at'] ?? j['endsAt']) as String?;
    return KickChallenge(
      id: (j['id'] ?? '').toString(),
      status: KickChallengeStatus.parse(j['status']),
      name: j['name'] as String?,
      progress: (j['progress'] as num?)?.toInt(),
      threshold: (j['threshold'] as num?)?.toInt(),
      endsAt: endsAtStr != null ? DateTime.tryParse(endsAtStr)?.toUtc() : null,
      featured: (j['featured'] as bool?) ?? false,
      winner: KickRewardCard.fromJson(j['winner']),
    );
  }

  /// Display name: [name], else 'Daily Reward' (or 'Event reward' when featured).
  String get title {
    if (name != null && name!.isNotEmpty) return name!;
    return featured ? 'Event reward' : 'Daily Reward';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickChallenge &&
          id == other.id &&
          status == other.status &&
          name == other.name &&
          progress == other.progress &&
          threshold == other.threshold &&
          endsAt == other.endsAt &&
          featured == other.featured &&
          winner == other.winner;

  @override
  int get hashCode => Object.hash(
    id,
    status,
    name,
    progress,
    threshold,
    endsAt,
    featured,
    winner,
  );
}

/// What a claim gave.
final class KickClaimResult {
  const KickClaimResult({
    this.card,
    this.duplicate = false,
    this.bonusWatchMinutes,
    this.nextLevel,
  });

  final KickRewardCard? card;
  final bool duplicate; // `consolation` present (map)
  final int? bonusWatchMinutes; // consolation.watch_time_minutes
  final String? nextLevel; // consolation.next_level_badge

  factory KickClaimResult.fromJson(Map<String, Object?> j) {
    final consolation = j['consolation'];
    final duplicate = (j['duplicate'] as bool?) ?? (consolation is Map);
    int? bonusWatchMinutes;
    String? nextLevel;
    if (consolation is Map) {
      bonusWatchMinutes = (consolation['watch_time_minutes'] as num?)?.toInt();
      nextLevel = consolation['next_level_badge']?.toString();
    }
    return KickClaimResult(
      card: KickRewardCard.fromJson(j['winner'] ?? j['card']),
      duplicate: duplicate,
      bonusWatchMinutes: bonusWatchMinutes,
      nextLevel: nextLevel,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickClaimResult &&
          card == other.card &&
          duplicate == other.duplicate &&
          bonusWatchMinutes == other.bonusWatchMinutes &&
          nextLevel == other.nextLevel;

  @override
  int get hashCode =>
      Object.hash(card, duplicate, bonusWatchMinutes, nextLevel);
}

/// One claim this app made, for the notification and the session history.
final class KickRewardClaim {
  const KickRewardClaim({
    required this.challengeTitle,
    required this.claimedAt,
    required this.result,
  });

  final String challengeTitle;
  final DateTime claimedAt;
  final KickClaimResult result;

  static String _capitalize(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1).toLowerCase();
  }

  /// One line: new card → '$challengeTitle: new ${rarity ?? ''} collectible' (collapse double spaces;
  /// rarity capitalised, e.g. 'Daily Reward: new Rare collectible');
  /// duplicate → '$challengeTitle: you already had this ${rarity} card' and, when bonusWatchMinutes != null,
  /// ' · +$bonusWatchMinutes min toward level ${nextLevel}' (or '… toward your next level' when nextLevel is null);
  /// no card at all → '$challengeTitle claimed'.
  String get summary {
    final card = result.card;
    if (card == null) {
      return '$challengeTitle claimed';
    }
    final rarity = card.rarity != null && card.rarity!.isNotEmpty
        ? _capitalize(card.rarity!)
        : null;
    if (!result.duplicate) {
      final phrase =
          rarity != null ? 'new $rarity collectible' : 'new collectible';
      return '$challengeTitle: $phrase';
    }
    final cardPhrase = rarity != null ? 'this $rarity card' : 'this card';
    final base = '$challengeTitle: you already had $cardPhrase';
    if (result.bonusWatchMinutes != null) {
      final bonus = result.nextLevel != null
          ? ' · +${result.bonusWatchMinutes} min toward level ${result.nextLevel}'
          : ' · +${result.bonusWatchMinutes} min toward your next level';
      return '$base$bonus';
    }
    return base;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickRewardClaim &&
          challengeTitle == other.challengeTitle &&
          claimedAt == other.claimedAt &&
          result == other.result;

  @override
  int get hashCode => Object.hash(challengeTitle, claimedAt, result);
}

final class KickLevel {
  const KickLevel({
    required this.level,
    required this.progressXp,
    required this.xpToNextLevel,
  });

  final int level, progressXp, xpToNextLevel;

  /// progress ÷ (progress + to next), 0 when both are 0. Kick shows only this bar.
  double get fraction {
    final total = progressXp + xpToNextLevel;
    if (total == 0) return 0.0;
    return progressXp / total;
  }

  factory KickLevel.fromJson(Map<String, Object?> j) {
    return KickLevel(
      level: (j['level'] as num?)?.toInt() ?? 0,
      progressXp:
          (j['progress_xp'] as num?)?.toInt() ??
          (j['progressXp'] as num?)?.toInt() ??
          0,
      xpToNextLevel:
          (j['xp_to_next_level'] as num?)?.toInt() ??
          (j['xpToNextLevel'] as num?)?.toInt() ??
          0,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickLevel &&
          level == other.level &&
          progressXp == other.progressXp &&
          xpToNextLevel == other.xpToNextLevel;

  @override
  int get hashCode => Object.hash(level, progressXp, xpToNextLevel);
}
