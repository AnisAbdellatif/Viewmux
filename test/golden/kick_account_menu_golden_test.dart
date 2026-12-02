@Tags(['golden'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_gamification.dart';
import 'package:viewmux/ui/kick/kick_account_menu.dart';

import 'golden_harness.dart';

void main() {
  testWidgets('KickAccountMenu, level and streak', (tester) async {
    final level = KickLevel.fromJson({
      'level': 3,
      'progress_xp': 26,
      'xp_to_next_level': 74,
    })!;
    final streak = KickStreak.fromJson({
      'current_streak': 0,
      'cells': [
        {'streak_number': 1, 'status': 'pending'},
      ],
    });
    await expectGolden(
      tester,
      'kick_account_menu',
      SizedBox(
        width: 300,
        child: KickAccountMenu(
          username: 'compte_ta3_aloo',
          level: AsyncData(level),
          streak: AsyncData(streak),
          onDismiss: () {},
          onViewChannel: () {},
          onOpenLink: (_) {},
          onDrops: () {},
          onSettings: () {},
          onSignOut: () {},
        ),
      ),
      size: const Size(340, 900),
    );
  });
}
