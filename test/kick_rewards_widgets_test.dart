import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_rewards.dart';
import 'package:viewmux/ui/kick/rewards/kick_rewards_controller.dart';
import 'package:viewmux/ui/kick/rewards/kick_rewards_widgets.dart';

class _FixedRewards extends KickRewardsController {
  _FixedRewards(this._fixed);
  final KickRewardsState _fixed;

  @override
  KickRewardsState build() => _fixed;
}

void main() {
  testWidgets('Inactive state shows sign-in sentence', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kickRewardsProvider.overrideWith(
            () => _FixedRewards(const KickRewardsState(active: false)),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: KickRewardsPanel()),
        ),
      ),
    );

    expect(
      find.text(
        'Sign in to Kick with a session token to claim Daily Rewards automatically.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'Active with inProgress 37/60 challenge and level 42 shows watch time and level',
    (tester) async {
      final state = KickRewardsState(
        active: true,
        challenges: const [
          KickChallenge(
            id: 'c1',
            status: KickChallengeStatus.inProgress,
            progress: 37,
            threshold: 60,
          ),
        ],
        level: const KickLevel(
          level: 42,
          progressXp: 100,
          xpToNextLevel: 200,
        ),
        checkedAt: DateTime.utc(2026, 11, 30, 12),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kickRewardsProvider.overrideWith(() => _FixedRewards(state)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: KickRewardsPanel()),
          ),
        ),
      );

      expect(find.text('37 of 60 min watched on Kick'), findsOneWidget);
      expect(find.text('Level 42'), findsOneWidget);
    },
  );

  testWidgets('Shows error text when error is present', (tester) async {
    final state = KickRewardsState(
      active: true,
      error: 'Could not reach Kick',
      checkedAt: DateTime.utc(2026, 11, 30, 12),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kickRewardsProvider.overrideWith(() => _FixedRewards(state)),
        ],
        child: const MaterialApp(
          home: Scaffold(body: KickRewardsPanel()),
        ),
      ),
    );

    expect(find.text('Could not reach Kick'), findsOneWidget);
  });

  testWidgets('Checking state shows progress indicator and text', (
    tester,
  ) async {
    const state = KickRewardsState(active: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kickRewardsProvider.overrideWith(() => _FixedRewards(state)),
        ],
        child: const MaterialApp(
          home: Scaffold(body: KickRewardsPanel()),
        ),
      ),
    );

    expect(find.text('Checking with Kick…'), findsOneWidget);
  });

  testWidgets('showKickRewardsDialog displays dialog and closes', (
    tester,
  ) async {
    const state = KickRewardsState(active: false);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kickRewardsProvider.overrideWith(() => _FixedRewards(state)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => ElevatedButton(
                    onPressed: () => showKickRewardsDialog(context),
                    child: const Text('Open'),
                  ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(KickRewardsPanel), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
  });
}
