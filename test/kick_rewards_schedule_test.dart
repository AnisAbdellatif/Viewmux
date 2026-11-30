import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_rewards.dart';
import 'package:viewmux/ui/kick/rewards/kick_rewards_controller.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 12);

  group('nextRewardsCheck', () {
    test('in_progress 37/60, ends tomorrow 00:00 → 23 min', () {
      final challenge = KickChallenge(
        id: '1',
        status: KickChallengeStatus.inProgress,
        progress: 37,
        threshold: 60,
        endsAt: DateTime.utc(2026, 12, 1, 0, 0),
      );
      final delay = nextRewardsCheck([challenge], now);
      expect(delay, const Duration(minutes: 23));
    });

    test('in_progress 60/60 (not yet flipped) → 1 min', () {
      final challenge = KickChallenge(
        id: '1',
        status: KickChallengeStatus.inProgress,
        progress: 60,
        threshold: 60,
      );
      final delay = nextRewardsCheck([challenge], now);
      expect(delay, const Duration(minutes: 1));
    });

    test('in_progress with nulls → 15 min', () {
      const challenge = KickChallenge(
        id: '1',
        status: KickChallengeStatus.inProgress,
      );
      final delay = nextRewardsCheck([challenge], now);
      expect(delay, const Duration(minutes: 15));
    });

    test('claimed, ends in 12 h → 3 h (cap)', () {
      final challenge = KickChallenge(
        id: '1',
        status: KickChallengeStatus.claimed,
        endsAt: now.add(const Duration(hours: 12)),
      );
      final delay = nextRewardsCheck([challenge], now);
      expect(delay, const Duration(hours: 3));
    });

    test('claimed, ends in 20 min → 21 min', () {
      final challenge = KickChallenge(
        id: '1',
        status: KickChallengeStatus.claimed,
        endsAt: now.add(const Duration(minutes: 20)),
      );
      final delay = nextRewardsCheck([challenge], now);
      expect(delay, const Duration(minutes: 21));
    });

    test('in_progress 0/60 ending in 10 min → 11 min (reset wins)', () {
      final challenge = KickChallenge(
        id: '1',
        status: KickChallengeStatus.inProgress,
        progress: 0,
        threshold: 60,
        endsAt: now.add(const Duration(minutes: 10)),
      );
      final delay = nextRewardsCheck([challenge], now);
      expect(delay, const Duration(minutes: 11));
    });

    test('empty list → 1 h', () {
      final delay = nextRewardsCheck([], now);
      expect(delay, const Duration(hours: 1));
    });

    test(
      'min over several challenges (claimed ending in 12 h + in_progress 50/60) → 10 min',
      () {
        final claimed = KickChallenge(
          id: '1',
          status: KickChallengeStatus.claimed,
          endsAt: now.add(const Duration(hours: 12)),
        );
        const inProgress = KickChallenge(
          id: '2',
          status: KickChallengeStatus.inProgress,
          progress: 50,
          threshold: 60,
        );
        final delay = nextRewardsCheck([claimed, inProgress], now);
        expect(delay, const Duration(minutes: 10));
      },
    );
  });
}
