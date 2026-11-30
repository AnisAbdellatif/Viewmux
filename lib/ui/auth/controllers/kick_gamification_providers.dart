import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/kick_gamification.dart';

/// The signed-in viewer's level, fetched while the account menu is open (autoDispose:
/// only the open menu watches it, so each opening reads it fresh, as kick.com does).
final kickLevelProvider = FutureProvider.autoDispose<KickLevel?>((ref) async {
  final account = await ref.watch(kickAuthProvider.future);
  if (account == null) return null;
  return ref.read(kickSessionServiceProvider).fetchLevel(account.sessionToken);
});

/// The signed-in viewer's daily streak, fetched while the account menu is open (autoDispose:
/// only the open menu watches it, so each opening reads it fresh, as kick.com does).
final kickStreakProvider = FutureProvider.autoDispose<KickStreak?>((ref) async {
  final account = await ref.watch(kickAuthProvider.future);
  if (account == null) return null;
  return ref.read(kickSessionServiceProvider).fetchStreak(account.sessionToken);
});
