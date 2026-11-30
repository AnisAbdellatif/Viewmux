import 'dart:io';

import 'package:kicksdk/io.dart' as sdk;

import '../../domain/models/kick_gamification.dart';
import '../../domain/models/kick_rewards.dart';
import '../../ui/kick/rewards/kick_rewards_data.dart';

/// Kick's Daily Rewards for the desktop, through kicksdk with the session token.
final class KickRewardsClient implements KickRewardsSource {
  KickRewardsClient(this._session);
  final String _session;

  @override
  Future<List<KickChallenge>> challenges() => _call(
    (http) async => [
      for (final c in await sdk.fetchChallenges(_session, http: http))
        KickChallenge.fromJson(c.cast<String, Object?>()),
    ],
  );

  @override
  Future<KickClaimResult> claim(String challengeId) => _call(
    (http) async => KickClaimResult.fromJson(
      (await sdk.claimChallenge(
        _session,
        challengeId,
        http: http,
      )).cast<String, Object?>(),
    ),
  );

  @override
  Future<KickLevel?> level() => _call(
    (http) async => KickLevel.fromJson(
      (await sdk.fetchLevel(_session, http: http)).cast<String, Object?>(),
    ),
  );

  Future<T> _call<T>(Future<T> Function(HttpClient) f) async {
    // An honest User-Agent: Kick's Cloudflare rejects a spoofed browser one.
    final http = HttpClient()..userAgent = 'Viewmux/1.0';
    try {
      return await f(http);
    } on sdk.KickException catch (e) {
      if (e.status == 401 || e.status == 403) {
        throw const KickRewardsAuthException();
      }
      rethrow;
    } finally {
      http.close(force: true);
    }
  }
}
