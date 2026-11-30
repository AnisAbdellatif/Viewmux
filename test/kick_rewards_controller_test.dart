import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_gamification.dart';
import 'package:viewmux/domain/models/kick_rewards.dart';
import 'package:viewmux/ui/kick/rewards/kick_rewards_controller.dart';
import 'package:viewmux/ui/kick/rewards/kick_rewards_data.dart';

class FakeRewardsSource implements KickRewardsSource {
  final List<List<KickChallenge>> challengeQueue = [];
  final List<String> claimedIds = [];
  Future<KickClaimResult> Function(String id)? onClaim;
  int levelCalls = 0;
  KickLevel levelResult = const KickLevel(
    level: 2,
    progressXp: 50,
    xpToNextLevel: 50,
  );
  Object? challengesError;
  Future<List<KickChallenge>> Function()? onChallenges;

  @override
  Future<List<KickChallenge>> challenges() async {
    if (onChallenges != null) {
      return onChallenges!();
    }
    if (challengesError != null) {
      throw challengesError!;
    }
    if (challengeQueue.isNotEmpty) {
      return challengeQueue.removeAt(0);
    }
    return [];
  }

  @override
  Future<KickClaimResult> claim(String challengeId) async {
    claimedIds.add(challengeId);
    if (onClaim != null) {
      return onClaim!(challengeId);
    }
    return const KickClaimResult(
      card: KickRewardCard(rarity: 'Rare', imageUrl: 'https://card.png'),
    );
  }

  @override
  Future<KickLevel?> level() async {
    levelCalls++;
    return levelResult;
  }
}

void main() {
  test('1. Null source → active == false, fake never called', () async {
    final fake = FakeRewardsSource();
    final container = ProviderContainer(
      overrides: [kickRewardsSourceProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);

    container.listen(kickRewardsProvider, (_, _) {});
    final state = container.read(kickRewardsProvider);
    expect(state.active, false);

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(fake.claimedIds, isEmpty);
    expect(fake.levelCalls, 0);
  });

  test('2. One claimable challenge → claimed once, history.length == 1, '
      'lastClaim set, challenges reflect refetch (claimed), error == null, level loaded', () async {
    final fake = FakeRewardsSource();
    const claimable = KickChallenge(
      id: 'c1',
      status: KickChallengeStatus.claimable,
    );
    const claimed = KickChallenge(
      id: 'c1',
      status: KickChallengeStatus.claimed,
    );
    fake.challengeQueue.add([claimable]);
    fake.challengeQueue.add([claimed]);

    final container = ProviderContainer(
      overrides: [kickRewardsSourceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);

    container.listen(kickRewardsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final state = container.read(kickRewardsProvider);
    expect(fake.claimedIds, ['c1']);
    expect(state.history.length, 1);
    expect(state.lastClaim, isNotNull);
    expect(state.lastClaim!.challengeTitle, 'Daily Reward');
    expect(state.challenges.length, 1);
    expect(state.challenges.first.status, KickChallengeStatus.claimed);
    expect(state.error, isNull);
    expect(state.level, isNotNull);
    expect(fake.levelCalls, 1);
  });

  test('3. Claim throws but refetch shows it claimed → no error, no history, no backoff error', () async {
    final fake = FakeRewardsSource();
    const claimable = KickChallenge(
      id: 'c1',
      status: KickChallengeStatus.claimable,
    );
    const claimed = KickChallenge(
      id: 'c1',
      status: KickChallengeStatus.claimed,
    );
    fake.challengeQueue.add([claimable]);
    fake.challengeQueue.add([claimed]);
    fake.onClaim = (id) async => throw Exception('Claim failed remotely');

    final container = ProviderContainer(
      overrides: [kickRewardsSourceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);

    container.listen(kickRewardsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final state = container.read(kickRewardsProvider);
    expect(fake.claimedIds, ['c1']);
    expect(state.error, isNull);
    expect(state.history, isEmpty);
    expect(state.challenges.first.status, KickChallengeStatus.claimed);
  });

  test('4. Claim throws and refetch still claimable → error starts with Could not reach', () async {
    final fake = FakeRewardsSource();
    const claimable = KickChallenge(
      id: 'c1',
      status: KickChallengeStatus.claimable,
    );
    fake.challengeQueue.add([claimable]);
    fake.challengeQueue.add([claimable]);
    fake.onClaim = (id) async => throw Exception('Network error');

    final container = ProviderContainer(
      overrides: [kickRewardsSourceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);

    container.listen(kickRewardsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final state = container.read(kickRewardsProvider);
    expect(fake.claimedIds, ['c1']);
    expect(state.error, startsWith('Could not reach'));
  });

  test('5. challenges() throws KickRewardsAuthException → error == Kick rejected the session. Sign in again., nextCheck == null', () async {
    final fake = FakeRewardsSource();
    fake.challengesError = const KickRewardsAuthException();

    final container = ProviderContainer(
      overrides: [kickRewardsSourceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);

    container.listen(kickRewardsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final state = container.read(kickRewardsProvider);
    expect(state.error, 'Kick rejected the session. Sign in again.');
    expect(state.nextCheck, isNull);
  });

  test('6. Switching the override to null resets state to inactive', () async {
    final fake = FakeRewardsSource();
    fake.challengeQueue.add([
      const KickChallenge(id: 'c1', status: KickChallengeStatus.claimed),
    ]);

    KickRewardsSource? activeSource = fake;
    final dynamicSourceProvider = Provider<KickRewardsSource?>(
      (ref) => activeSource,
    );

    final container = ProviderContainer(
      overrides: [
        kickRewardsSourceProvider.overrideWith(
          (ref) => ref.watch(dynamicSourceProvider),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.listen(kickRewardsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));

    var state = container.read(kickRewardsProvider);
    expect(state.active, true);

    activeSource = null;
    container.invalidate(dynamicSourceProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    state = container.read(kickRewardsProvider);
    expect(state.active, false);
  });

  test(
    '7. claim 403 but re-read shows claimed → no error, schedule continues',
    () async {
      final fake = FakeRewardsSource();
      const claimable = KickChallenge(
        id: 'c1',
        status: KickChallengeStatus.claimable,
      );
      const claimed = KickChallenge(
        id: 'c1',
        status: KickChallengeStatus.claimed,
      );
      fake.challengeQueue.add([claimable]);
      fake.challengeQueue.add([claimed]);
      fake.onClaim = (id) async => throw const KickRewardsAuthException();

      final container = ProviderContainer(
        overrides: [kickRewardsSourceProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      container.listen(kickRewardsProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final state = container.read(kickRewardsProvider);
      expect(fake.claimedIds, ['c1']);
      expect(state.error, isNull);
      expect(state.nextCheck, isNotNull);
      expect(state.challenges.first.status, KickChallengeStatus.claimed);
    },
  );

  test('8. claim 403 and re-read 403 → stopped', () async {
    final fake = FakeRewardsSource();
    const claimable = KickChallenge(
      id: 'c1',
      status: KickChallengeStatus.claimable,
    );
    var calls = 0;
    fake.onChallenges = () async {
      calls++;
      if (calls == 1) return [claimable];
      throw const KickRewardsAuthException();
    };
    fake.onClaim = (id) async => throw const KickRewardsAuthException();

    final container = ProviderContainer(
      overrides: [kickRewardsSourceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);

    container.listen(kickRewardsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final state = container.read(kickRewardsProvider);
    expect(fake.claimedIds, ['c1']);
    expect(state.error, 'Kick rejected the session. Sign in again.');
    expect(state.nextCheck, isNull);
  });
}
