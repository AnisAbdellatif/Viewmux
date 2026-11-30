import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_rewards.dart';

void main() {
  group('KickChallenge', () {
    test('fromJson on a full map parses all fields', () {
      final json = <String, Object?>{
        'id': 'ch_1',
        'status': 'in_progress',
        'progress': 37,
        'threshold': 60,
        'ends_at': '2026-12-01T00:00:00Z',
        'winner': null,
      };
      final challenge = KickChallenge.fromJson(json);

      expect(challenge.id, 'ch_1');
      expect(challenge.status, KickChallengeStatus.inProgress);
      expect(challenge.progress, 37);
      expect(challenge.threshold, 60);
      expect(challenge.endsAt, DateTime.utc(2026, 12, 1, 0, 0, 0));
      expect(challenge.winner, isNull);
      expect(challenge.featured, false);
      expect(challenge.title, 'Daily Reward');
    });

    test('fromJson on a featured claimed challenge with winner', () {
      final json = <String, Object?>{
        'id': 'ch_featured',
        'status': 'claimed',
        'featured': true,
        'winner': {
          'id': 'card_99',
          'rarity': 'Legendary',
          'card_url': 'https://kick.com/card.png',
        },
      };
      final challenge = KickChallenge.fromJson(json);

      expect(challenge.id, 'ch_featured');
      expect(challenge.status, KickChallengeStatus.claimed);
      expect(challenge.featured, true);
      expect(challenge.winner, isNotNull);
      expect(challenge.winner!.rarity, 'Legendary');
      expect(challenge.winner!.imageUrl, 'https://kick.com/card.png');
      expect(challenge.title, 'Event reward');
    });

    test('unknown status parses to unknown', () {
      final challenge = KickChallenge.fromJson({
        'id': 'ch_x',
        'status': 'unexpected_status_xyz',
      });
      expect(challenge.status, KickChallengeStatus.unknown);
    });

    test('title fallbacks and custom name', () {
      final custom = KickChallenge.fromJson({
        'id': '1',
        'status': 'in_progress',
        'name': 'Custom Challenge Name',
      });
      expect(custom.title, 'Custom Challenge Name');

      final defaultDaily = KickChallenge.fromJson({
        'id': '2',
        'status': 'in_progress',
      });
      expect(defaultDaily.title, 'Daily Reward');

      final featured = KickChallenge.fromJson({
        'id': '3',
        'status': 'in_progress',
        'featured': true,
      });
      expect(featured.title, 'Event reward');
    });
  });

  group('KickClaimResult', () {
    test('fromJson: new card', () {
      final json = <String, Object?>{
        'reveal_type': 'card',
        'winner': {
          'id': 'c1',
          'rarity': 'Rare',
          'card_url': 'https://kick.com/rare.png',
        },
      };
      final result = KickClaimResult.fromJson(json);

      expect(result.card, isNotNull);
      expect(result.card!.rarity, 'Rare');
      expect(result.card!.imageUrl, 'https://kick.com/rare.png');
      expect(result.duplicate, false);
      expect(result.bonusWatchMinutes, isNull);
      expect(result.nextLevel, isNull);
    });

    test('fromJson: duplicate with consolation', () {
      final json = <String, Object?>{
        'reveal_type': 'card',
        'winner': {
          'id': 'c2',
          'rarity': 'Common',
          'card_url': 'https://kick.com/common.png',
        },
        'consolation': {
          'watch_time_minutes': 12,
          'next_level_badge': '43',
        },
      };
      final result = KickClaimResult.fromJson(json);

      expect(result.card, isNotNull);
      expect(result.duplicate, true);
      expect(result.bonusWatchMinutes, 12);
      expect(result.nextLevel, '43');
    });
  });

  group('KickRewardClaim.summary', () {
    test('new rare card', () {
      final claim = KickRewardClaim(
        challengeTitle: 'Daily Reward',
        claimedAt: DateTime.utc(2026, 11, 30),
        result: const KickClaimResult(
          card: KickRewardCard(
            rarity: 'rare',
            imageUrl: 'https://kick.com/rare.png',
          ),
        ),
      );
      expect(claim.summary, 'Daily Reward: new Rare collectible');
    });

    test('duplicate with bonus and level', () {
      final claim = KickRewardClaim(
        challengeTitle: 'Daily Reward',
        claimedAt: DateTime.utc(2026, 11, 30),
        result: const KickClaimResult(
          card: KickRewardCard(
            rarity: 'Common',
            imageUrl: 'https://kick.com/common.png',
          ),
          duplicate: true,
          bonusWatchMinutes: 12,
          nextLevel: '43',
        ),
      );
      expect(
        claim.summary,
        'Daily Reward: you already had this Common card · +12 min toward level 43',
      );
    });

    test('no card at all', () {
      final claim = KickRewardClaim(
        challengeTitle: 'Daily Reward',
        claimedAt: DateTime.utc(2026, 11, 30),
        result: const KickClaimResult(),
      );
      expect(claim.summary, 'Daily Reward claimed');
    });
  });

  group('KickLevel', () {
    test('fraction calculates progress / total', () {
      final level = KickLevel.fromJson({
        'level': 5,
        'progress_xp': 120,
        'xp_to_next_level': 80,
      });
      expect(level.fraction, 0.6);
    });

    test('fraction returns 0 when progress and xpToNextLevel are both 0', () {
      final level = KickLevel.fromJson({
        'level': 1,
        'progress_xp': 0,
        'xp_to_next_level': 0,
      });
      expect(level.fraction, 0.0);
    });
  });
}
