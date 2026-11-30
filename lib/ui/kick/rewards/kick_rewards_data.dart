/// Kick rewards data interface and provider.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/kick_gamification.dart';
import '../../../domain/models/kick_rewards.dart';

/// Kick's Daily Rewards, behind one seam like [KickChannelSource]: the desktop calls
/// kicksdk with the session token, the browser calls the relay. Each entry point overrides
/// [kickRewardsSourceProvider] with a source while a session-token account is signed in,
/// and null otherwise — null is what stops the auto-claimer.
abstract interface class KickRewardsSource {
  Future<List<KickChallenge>> challenges();
  Future<KickClaimResult> claim(String challengeId);
  Future<KickLevel?> level();
}

/// Kick refused the session: claiming stops until the viewer signs in again.
final class KickRewardsAuthException implements Exception {
  const KickRewardsAuthException([
    this.message = 'Kick rejected the session. Sign in again.',
  ]);

  final String message;

  @override
  String toString() => message;
}

final kickRewardsSourceProvider = Provider<KickRewardsSource?>((ref) => null);
