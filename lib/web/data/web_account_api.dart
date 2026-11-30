import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../domain/models/kick_follow.dart';
import '../config.dart';
import 'web_kick_api.dart' show WebKickException;

enum AccountKind { token, oauth }

final class WebAccount {
  const WebAccount({
    required this.username,
    required this.kind,
    this.avatarUrl,
  });
  final String username;
  final AccountKind kind;
  final String? avatarUrl;
}

/// What `/auth/me` says: who is signed in, and whether the server offers the
/// Kick OAuth route at all (it needs a registered Kick app).
final class AccountStatus {
  const AccountStatus({required this.oauthAvailable, this.account});
  final bool oauthAvailable;
  final WebAccount? account;

  bool get signedIn => account != null;

  /// Only a session token can read the followed list.
  bool get canFollowed => account?.kind == AccountKind.token;
}

/// The relay's account routes (`server/`). The secret (session token or OAuth
/// token) lives in the server's memory; the browser holds an HttpOnly cookie
/// it cannot read, so every call says `credentials: include`.
final class WebAccountApi {
  static const _timeout = Duration(seconds: 20);

  /// Where the browser goes to approve the app on Kick; the server brings it
  /// back to [returnPath] on this site.
  String oauthLoginUrl(String returnPath) =>
      '$hlsBase/auth/kick/login?return=${Uri.encodeQueryComponent(returnPath)}';

  Future<AccountStatus> status() async {
    final j = await _call('GET', '/auth/me');
    return AccountStatus(
      oauthAvailable: j['oauth'] == true,
      account: _account(j['user'], j['kind']),
    );
  }

  Future<void> signInWithToken(String token) =>
      _call('POST', '/auth/token', {'token': token});

  Future<void> signOut() => _call('POST', '/auth/logout');

  Future<List<KickChannelStatus>> followed() => _channels('/followed');

  /// kick.com's personal recommendations (session-token sign-in only).
  Future<List<KickChannelStatus>> recommended() => _channels('/recommended');

  Future<List<KickChannelStatus>> _channels(String path) async {
    final j = await _call('GET', path);
    return [
      for (final c in (j['channels'] as List? ?? const []))
        ?KickChannelStatus.fromRecommended((c as Map).cast<String, Object?>()),
    ];
  }

  Future<void> sendChat(String slug, String text) =>
      _call('POST', '/chat/${Uri.encodeComponent(slug)}', {'content': text});

  /// The viewer's balance on [slug] (session-token sign-in only).
  Future<int> points(String slug) async {
    final j = await _call('GET', '/points/${Uri.encodeComponent(slug)}');
    final points = j['points'];
    if (points is! num) {
      throw const WebKickException('The server answered without a balance.');
    }
    return points.toInt();
  }

  Future<void> redeem(
    String slug,
    String rewardId, {
    required String transactionId,
    String? message,
  }) => _call('POST', '/points/${Uri.encodeComponent(slug)}/redeem', {
    'reward_id': rewardId,
    'transaction_id': transactionId,
    'message': ?message,
  });

  static WebAccount? _account(Object? user, Object? kind) {
    if (user is! Map || kind is! String) return null;
    return WebAccount(
      username: '${user['username'] ?? 'Kick user'}',
      avatarUrl: user['avatar'] as String?,
      kind: kind == 'token' ? AccountKind.token : AccountKind.oauth,
    );
  }

  Future<Map<String, dynamic>> _call(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    try {
      final init = web.RequestInit(
        method: method,
        credentials: 'include',
        headers:
            {
                  'Accept': 'application/json',
                  if (body != null) 'Content-Type': 'application/json',
                }.jsify()!
                as web.HeadersInit,
        body: body == null ? null : jsonEncode(body).toJS,
      );
      final response = await web.window
          .fetch('$hlsBase$path'.toJS, init)
          .toDart
          .timeout(_timeout);
      final text = (await response.text().toDart.timeout(_timeout)).toDart;
      final json = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
      if (response.status == 200 && json is Map<String, dynamic>) return json;
      final error = json is Map ? json['error'] : null;
      throw WebKickException(
        error is String ? error : 'The server answered ${response.status}.',
      );
    } on WebKickException {
      rethrow;
    } on TimeoutException {
      throw const WebKickException('The server did not answer in time.');
    } catch (_) {
      // fetch rejects with a TypeError on network failure or blocked CORS.
      throw const WebKickException('Could not reach the server.');
    }
  }
}
