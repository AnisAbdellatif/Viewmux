import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_gamification.dart';
import 'package:viewmux/ui/kick/kick_account_menu.dart';

void main() {
  group('KickLevel.fromJson', () {
    test('parses level, xp, and badge URL', () {
      final level = KickLevel.fromJson({
        'level': 49,
        'progress_xp': 830,
        'xp_to_next_level': 170,
        'badge_image': 'u',
      });
      expect(level, isNotNull);
      expect(level!.level, 49);
      expect(level.progress, closeTo(0.83, 0.001));
      expect(level.badgeUrl, 'u');
    });

    test('returns null when level is not a number', () {
      expect(KickLevel.fromJson({'level': 'x'}), isNull);
      expect(KickLevel.fromJson({}), isNull);
    });

    test('defaults missing XP to 0 and computes progress 0', () {
      final level = KickLevel.fromJson({'level': 3});
      expect(level, isNotNull);
      expect(level!.level, 3);
      expect(level.progress, 0.0);
      expect(level.badgeUrl, isNull);
    });
  });

  group('KickStreak.fromJson', () {
    test(
      'pads fewer than 7 cells with future days numbered after the last',
      () {
        final streak = KickStreak.fromJson({
          'current_streak': 3,
          'cells': [
            {'streak_number': 1, 'status': 'claimed'},
            {'streak_number': 2, 'status': 'claimed'},
            {'streak_number': 3, 'status': 'claimed'},
            {'streak_number': 4, 'status': 'pending'},
          ],
          'recharges': 1,
          'can_recharge': true,
        });

        expect(streak.current, 3);
        expect(streak.recharges, 1);
        expect(streak.canRecharge, isTrue);
        expect(streak.days.length, 7);
        expect(streak.days.map((d) => d.number).toList(), [
          1,
          2,
          3,
          4,
          5,
          6,
          7,
        ]);
        expect(streak.days.map((d) => d.status).toList(), [
          KickStreakDayStatus.claimed,
          KickStreakDayStatus.claimed,
          KickStreakDayStatus.claimed,
          KickStreakDayStatus.pending,
          KickStreakDayStatus.future,
          KickStreakDayStatus.future,
          KickStreakDayStatus.future,
        ]);
      },
    );

    test('drops cells beyond 7 from the front (keeps newest 7)', () {
      final streak = KickStreak.fromJson({
        'cells': [
          for (var i = 1; i <= 9; i++)
            {'streak_number': i, 'status': 'claimed'},
        ],
      });

      expect(streak.days.length, 7);
      expect(streak.days.map((d) => d.number).toList(), [3, 4, 5, 6, 7, 8, 9]);
    });

    test('pads empty cells with 7 future days numbered 1..7', () {
      final streak = KickStreak.fromJson({});

      expect(streak.days.length, 7);
      expect(streak.days.map((d) => d.number).toList(), [1, 2, 3, 4, 5, 6, 7]);
      expect(
        streak.days.every((d) => d.status == KickStreakDayStatus.future),
        isTrue,
      );
    });

    test('treats unknown status string as future', () {
      final streak = KickStreak.fromJson({
        'cells': [
          {'streak_number': 1, 'status': 'weird'},
        ],
      });

      expect(streak.days.first.status, KickStreakDayStatus.future);
    });
  });

  group('KickAccountMenu widget tests', () {
    testWidgets(
      'finds username, level chip, pill, streak, channel, row labels, and sign out',
      (tester) async {
        const level = KickLevel(level: 49, progressXp: 830, xpToNextLevel: 170);
        final streak = KickStreak.fromJson({
          'current_streak': 3,
          'recharges': 2,
          'cells': [
            {'streak_number': 1, 'status': 'claimed'},
            {'streak_number': 2, 'status': 'claimed'},
            {'streak_number': 3, 'status': 'claimed'},
          ],
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: KickAccountMenu(
                  username: 'README_md',
                  avatarUrl: null,
                  level: const AsyncData(level),
                  streak: AsyncData(streak),
                  onDismiss: () {},
                  onViewChannel: () {},
                  onOpenLink: (_) {},
                  onDrops: () {},
                  onSettings: () {},
                  onSignOut: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('README_md'), findsOneWidget);
        expect(
          find.textContaining('towards Lvl 50', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('Lvl 49'), findsOneWidget);
        expect(find.text('x3'), findsOneWidget);
        expect(find.text('Streaks'), findsOneWidget);
        expect(find.text('View your channel'), findsOneWidget);
        expect(find.text('Creator dashboard'), findsOneWidget);
        expect(find.text('Subscriptions'), findsOneWidget);
        expect(find.text('Drops & rewards'), findsOneWidget);
        expect(find.text('Collectibles'), findsOneWidget);
        expect(find.text('Display language'), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);
      },
    );

    testWidgets('tapping Subscriptions calls onDismiss then onOpenLink', (
      tester,
    ) async {
      final log = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: KickAccountMenu(
                username: 'README_md',
                level: const AsyncData(null),
                streak: const AsyncData(null),
                onDismiss: () => log.add('dismiss'),
                onOpenLink: (link) => log.add('link: ${link.name}'),
                onDrops: () {},
                onSignOut: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Subscriptions'));
      await tester.pump();

      expect(log, ['dismiss', 'link: subscriptions']);
    });

    testWidgets(
      'tapping Drops & rewards calls onDrops; with dropsCount: 2 finds 2',
      (tester) async {
        final log = <String>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: KickAccountMenu(
                  username: 'README_md',
                  level: const AsyncData(null),
                  streak: const AsyncData(null),
                  dropsCount: 2,
                  onDismiss: () => log.add('dismiss'),
                  onOpenLink: (_) {},
                  onDrops: () => log.add('drops'),
                  onSignOut: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2'), findsOneWidget);

        await tester.tap(find.text('Drops & rewards'));
        await tester.pump();

        expect(log, ['dismiss', 'drops']);
      },
    );

    testWidgets(
      'streak error and null level hides Streaks and towards; null onViewChannel and onSettings hide them',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: KickAccountMenu(
                  username: 'README_md',
                  level: const AsyncData(null),
                  streak: AsyncError('network down', StackTrace.empty),
                  onDismiss: () {},
                  onViewChannel: null,
                  onOpenLink: (_) {},
                  onDrops: () {},
                  onSettings: null,
                  onSignOut: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('README_md'), findsOneWidget);
        expect(find.text('Streaks'), findsNothing);
        expect(
          find.textContaining('towards', findRichText: true),
          findsNothing,
        );
        expect(find.text('View your channel'), findsNothing);
        expect(find.text('Settings'), findsNothing);
      },
    );

    testWidgets(
      'KickAccountPopover: tap anchor opens, tap outside closes, Escape key closes',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: KickAccountPopover(
                  anchorBuilder: (context, toggle) =>
                      TextButton(onPressed: toggle, child: const Text('open')),
                  menuBuilder: (context, close) => const Text('panel'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('panel'), findsNothing);

        // Open menu
        await tester.tap(find.text('open'));
        await tester.pump();
        expect(find.text('panel'), findsOneWidget);

        // Tap elsewhere to close
        await tester.tapAt(const Offset(5, 5));
        await tester.pump();
        expect(find.text('panel'), findsNothing);

        // Open menu again
        await tester.tap(find.text('open'));
        await tester.pump();
        expect(find.text('panel'), findsOneWidget);

        // Press Escape to close
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('panel'), findsNothing);
      },
    );

    testWidgets('tapping extraAction calls onDismiss then extraAction.onTap', (
      tester,
    ) async {
      final log = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: KickAccountMenu(
                username: 'README_md',
                level: const AsyncData(null),
                streak: const AsyncData(null),
                onDismiss: () => log.add('dismiss'),
                onOpenLink: (_) {},
                onDrops: () {},
                onSignOut: () {},
                extraAction: (
                  label: 'Add a session token',
                  icon: Icons.key,
                  onTap: () => log.add('extraAction'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add a session token'), findsOneWidget);
      expect(find.byIcon(Icons.key), findsOneWidget);

      await tester.tap(find.text('Add a session token'));
      await tester.pump();

      expect(log, ['dismiss', 'extraAction']);
    });
  });

  group('KickAccountPopover', () {
    Widget buildHarness() => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topRight,
          child: KickAccountPopover(
            anchorBuilder: (context, toggle) =>
                TextButton(onPressed: toggle, child: const Text('anchor')),
            menuBuilder: (context, close) => SizedBox(
              width: 200,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('panel'),
                  TextButton(onPressed: close, child: const Text('close me')),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('tapping the anchor opens and toggles the panel', (
      tester,
    ) async {
      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.text('anchor'));
      await tester.pumpAndSettle();
      expect(find.text('panel'), findsOneWidget);

      await tester.tap(find.text('anchor'));
      await tester.pumpAndSettle();
      expect(find.text('panel'), findsNothing);
    });

    testWidgets('Escape closes the panel', (tester) async {
      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.text('anchor'));
      await tester.pumpAndSettle();
      expect(find.text('panel'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('panel'), findsNothing);
    });

    testWidgets('tapping outside closes the panel', (tester) async {
      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.text('anchor'));
      await tester.pumpAndSettle();
      expect(find.text('panel'), findsOneWidget);

      await tester.tapAt(const Offset(5, 500));
      await tester.pumpAndSettle();
      expect(find.text('panel'), findsNothing);
    });

    testWidgets('close callback closes the panel', (tester) async {
      await tester.pumpWidget(buildHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.text('anchor'));
      await tester.pumpAndSettle();
      expect(find.text('panel'), findsOneWidget);

      await tester.tap(find.text('close me'));
      await tester.pumpAndSettle();
      expect(find.text('panel'), findsNothing);
    });
  });
}
