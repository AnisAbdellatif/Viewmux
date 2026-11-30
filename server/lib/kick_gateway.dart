/// The real [KickGateway]: kicksdk's requests and parsers over dart:io. Kept
/// apart from accounts.dart so tests of the account logic never load
/// kicksdk's native library.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kicksdk/io.dart';
import 'package:kicksdk/io.dart' as sdk show claimChallenge;

import 'accounts.dart' as acc;
import 'accounts.dart'
    show AccountConfig, AccountError, KickGateway, OAuthTokens;

const _scopes = ['user:read', 'chat:write'];
const _timeout = Duration(seconds: 10);

final class KickSdkGateway implements KickGateway {
  KickSdkGateway(this._config);
  final AccountConfig _config;

  /// Kick's own reasons (slow mode, banned) are worth showing; a rejected
  /// credential is the viewer's to fix; anything else is Kick's trouble.
  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on KickException catch (e) {
      if (e.status == 401 || e.status == 403) {
        throw const AccountError(401, 'Kick rejected that sign-in.');
      }
      final reason = e.message
          .replaceFirst(RegExp(r'^Kick answered \d+:?\s*'), '')
          .trim();
      final m = reason.isEmpty
          ? 'Kick refused that (HTTP ${e.status}).'
          : (reason.length > 200 ? reason.substring(0, 200) : reason);
      throw AccountError(e.status == null ? 502 : 422, m);
    } on TimeoutException {
      throw const AccountError(504, 'Kick did not answer in time.');
    }
  }

  @override
  Future<acc.Json> sessionUser(String session) async {
    try {
      return await _guard(() => fetchSessionUser(session));
    } on AccountError catch (e) {
      // A bad token does not always come back as 401: Kick can answer 200
      // with something that is not a user, which kicksdk reports as a shape
      // error. Either way the viewer needs to paste a different token.
      if (e.status == 504) rethrow;
      throw const AccountError(401, 'Kick did not accept that session token.');
    }
  }

  @override
  Future<List<acc.Json>> followed(String session) =>
      _guard(() => fetchAllFollowed(session));

  @override
  Future<List<acc.Json>> recommended(String session) =>
      _guard(() => fetchRecommended(session: session));

  @override
  Future<List<acc.Json>> challenges(String session) =>
      _guard(() => fetchChallenges(session));

  @override
  Future<acc.Json> claimChallenge(String session, String challengeId) =>
      _guard(() => sdk.claimChallenge(session, challengeId));

  @override
  Future<acc.Json> level(String session) => _guard(() => fetchLevel(session));

  @override
  Future<acc.Json> streak(String session) => _guard(() => fetchStreak(session));

  @override
  Future<({int chatroomId, int userId})> channel(String slug) =>
      _guard(() async {
        final c = await fetchChannel(slug);
        return (
          chatroomId: (c['chatroom_id'] as num).toInt(),
          userId: (c['user_id'] as num).toInt(),
        );
      });

  @override
  Future<void> sendWithSession(String session, int chatroomId, String text) =>
      _guard(() => sendChatMessage(session, chatroomId, text));

  @override
  Future<int> points(String session, String slug) =>
      _guard(() => fetchPoints(session, slug));

  @override
  Future<void> redeem(
    String session,
    String slug,
    String rewardId,
    String transactionId,
    String? message,
  ) => _guard(
    () =>
        redeemReward(session, slug, rewardId, transactionId, message: message),
  );

  @override
  ({String state, String verifier, String url}) startOAuth() {
    final pkce = OAuth.newPkce();
    final verifier = pkce['verifier'] as String;
    final state = OAuth.newState();
    final url = OAuth.authorizeUrl(
      _config.clientId!,
      _config.redirectUri!,
      _scopes,
      state,
      verifier,
    );
    return (state: state, verifier: verifier, url: url);
  }

  @override
  Future<OAuthTokens> exchangeCode(String code, String verifier) =>
      _guard(() async {
        final (s, b) = await _send(
          OAuth.codeRequest(
            _config.clientId!,
            _config.clientSecret!,
            _config.redirectUri!,
            code,
            verifier,
          ),
        );
        return _tokens(OAuth.parseUserToken(s, b));
      });

  @override
  Future<OAuthTokens> refresh(String refreshToken) => _guard(() async {
    final (s, b) = await _send(
      OAuth.refreshRequest(
        _config.clientId!,
        _config.clientSecret!,
        refreshToken,
      ),
    );
    return _tokens(OAuth.parseUserToken(s, b));
  });

  OAuthTokens _tokens(acc.Json j) => (
    accessToken: j['access_token'] as String,
    refreshToken: j['refresh_token'] as String?,
    expiresInSeconds: (j['expires_in'] as num?)?.toInt() ?? 3600,
  );

  @override
  Future<acc.Json> oauthUser(String accessToken) => _guard(() async {
    final (s, b) = await _send(PublicApi.usersRequest(accessToken));
    final u = PublicApi.parseUsers(s, b).first;
    return {
      'id': u['user_id'],
      'username': u['name'],
      'channel_slug': null,
      'profile_picture': u['profile_picture'],
    };
  });

  @override
  Future<void> sendWithToken(String accessToken, int userId, String text) =>
      _guard(() async {
        final (s, b) = await _send(Chat.sendRequest(accessToken, userId, text));
        final r = Chat.parseSend(s, b);
        if (r['is_sent'] != true) {
          throw const AccountError(422, 'Kick did not send the message.');
        }
      });

  @override
  Future<void> revoke(String token) => _guard(() async {
    final (s, b) = await _send(
      OAuth.revokeRequest(token, tokenTypeHint: 'access_token'),
    );
    OAuth.parseRevoke(s, b);
  });

  /// kicksdk's own sender is private; this is the same thing: honest UA, the
  /// request exactly as built, whole answer inside [_timeout].
  Future<(int, String)> _send(KickRequest r) async {
    final client = HttpClient()..userAgent = 'Viewmux/1.0';
    try {
      Future<(int, String)> go() async {
        final req = await client.openUrl(r.method, r.url);
        for (final (k, v) in r.headers) {
          req.headers.set(k, v);
        }
        if (r.body != null) req.write(r.body);
        final res = await req.close();
        return (res.statusCode, await res.transform(utf8.decoder).join());
      }

      return await go().timeout(_timeout);
    } finally {
      client.close(force: true);
    }
  }
}
