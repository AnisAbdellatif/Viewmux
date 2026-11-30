/// Viewer accounts for the web app. Two ways in, chosen by the viewer:
///
/// * **Session token** (`kind: token`): the website's own `session_token`. A
///   full-account credential, but the only thing that lists followed channels.
/// * **OAuth** (`kind: oauth`): Kick's consent flow (PKCE), scoped to
///   `user:read` and `chat:write`. Cannot list followed channels.
///
/// The browser never holds either secret: it gets an opaque, HttpOnly session
/// id: an HttpOnly cookie that holds the account itself, sealed (AES-GCM) with
/// a key only this server has, so the browser can store it but not read it and
/// nothing is kept here: a restart or a second instance with the same
/// `SESSION_KEY` still recognises it. No I/O: [KickGateway] is the only door to
/// Kick, so tests fake it.
library;

import 'session_seal.dart';

export 'session_seal.dart' show Json;

/// A failure from Kick or from the viewer's input, with the HTTP status the
/// route should answer.
final class AccountError implements Exception {
  const AccountError(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => 'AccountError($status): $message';
}

typedef OAuthTokens = ({
  String accessToken,
  String? refreshToken,
  int expiresInSeconds,
});

/// Everything the accounts need from Kick. The real one is `KickSdkGateway`.
abstract interface class KickGateway {
  /// `{id, username, channel_slug, channel_id, profile_picture}`.
  Future<Json> sessionUser(String session);

  /// kicksdk's followed-channel maps: `slug`, `username`, `live`, `viewers`,
  /// `title`, `category`, `profile_picture`.
  Future<List<Json>> followed(String session);

  /// kick.com's personal sidebar for [session]: the same keys as [followed]
  /// plus `thumbnail`.
  Future<List<Json>> recommended(String session);

  /// The viewer's Daily Reward / event challenges (kicksdk's maps).
  Future<List<Json>> challenges(String session);

  /// Claims one challenge: kicksdk's claim map.
  Future<Json> claimChallenge(String session, String challengeId);

  /// kicksdk's level map; needs the session token.
  Future<Json> level(String session);

  /// kicksdk's streak map; needs the session token.
  Future<Json> streak(String session);

  Future<({int chatroomId, int userId})> channel(String slug);
  Future<void> sendWithSession(String session, int chatroomId, String text);

  /// The session's channel-points balance on [slug].
  Future<int> points(String session, String slug);

  /// Redeems [rewardId] on [slug] as the session.
  Future<void> redeem(
    String session,
    String slug,
    String rewardId,
    String transactionId,
    String? message,
  );

  ({String state, String verifier, String url}) startOAuth();
  Future<OAuthTokens> exchangeCode(String code, String verifier);
  Future<OAuthTokens> refresh(String refreshToken);

  /// `{id, username, channel_slug?, profile_picture}` of the token's user.
  Future<Json> oauthUser(String accessToken);
  Future<void> sendWithToken(String accessToken, int userId, String text);
  Future<void> revoke(String token);
}

enum AccountKind { token, oauth }

final class Account {
  Account({
    required this.kind,
    required this.secret,
    required this.user,
    this.refreshToken,
    this.expiresAt,
    this.sessionEnds,
  });

  final AccountKind kind;

  /// The session token, or the OAuth access token. Never leaves the server:
  /// the browser holds it only sealed.
  String secret;
  String? refreshToken;
  DateTime? expiresAt;
  final Json user;

  /// When the cookie stops working. Set once, at sign-in, and not slid: every
  /// re-issue (an OAuth refresh) keeps it.
  DateTime? sessionEnds;

  /// Followed channels exist only behind the website session.
  bool get canFollowed => kind == AccountKind.token;

  Json toJson() => {
    'kind': kind.name,
    'secret': secret,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt?.toUtc().toIso8601String(),
    'user': user,
    'ends': sessionEnds?.toUtc().toIso8601String(),
  };

  /// Null for a payload this version cannot read (refused rather than guessed at).
  static Account? tryFromJson(Json j) {
    try {
      final kind = AccountKind.values.byName(j['kind'] as String);
      final expires = j['expiresAt'] as String?;
      return Account(
        kind: kind,
        secret: j['secret'] as String,
        refreshToken: j['refreshToken'] as String?,
        expiresAt: expires == null ? null : DateTime.parse(expires),
        user: Map<String, Object?>.from(j['user'] as Map),
        sessionEnds: DateTime.parse(j['ends'] as String),
      );
    } on Object {
      return null;
    }
  }
}

final class AccountConfig {
  const AccountConfig({
    this.clientId,
    this.clientSecret,
    this.redirectUri,
    this.appOrigin = '',
    this.secureCookie = false,
    this.sessionKey = '',
  });

  final String? clientId;
  final String? clientSecret;

  /// Exactly the redirect URI registered with Kick, i.e.
  /// `https://<server>/auth/kick/callback`.
  final String? redirectUri;

  /// Where the browser goes after OAuth. Empty: the server's own origin (it
  /// hosts the build). Set it when the app runs elsewhere (dev: Flutter's).
  final String appOrigin;

  /// Force the Secure flag even where the request does not look like https.
  final bool secureCookie;

  /// Seals the session cookie; at least [minSessionKeyLength] characters, e.g.
  /// `openssl rand -base64 32`. Unset: a key made at start, so sessions end
  /// when the server restarts. Changing it signs everyone out, nothing more.
  final String sessionKey;
  static const minSessionKeyLength = 16;

  bool get oauthEnabled =>
      (clientId ?? '').isNotEmpty &&
      (clientSecret ?? '').isNotEmpty &&
      (redirectUri ?? '').isNotEmpty;

  factory AccountConfig.fromEnv(Map<String, String> env) => AccountConfig(
    clientId: env['KICK_CLIENT_ID'],
    clientSecret: env['KICK_CLIENT_SECRET'],
    redirectUri: env['KICK_REDIRECT_URI'],
    appOrigin: (env['APP_ORIGIN'] ?? '').replaceAll(RegExp(r'/+$'), ''),
    secureCookie: env['COOKIE_SECURE'] == '1',
    sessionKey: env['SESSION_KEY'] ?? '',
  );
}

/// A relative path on the app, or `/`. Anything else (a scheme, `//host`, a
/// backslash) would turn the post-login redirect into an open redirect.
String safeReturnPath(String? p) =>
    p != null &&
        RegExp(r'^/(?![/\\])[A-Za-z0-9_\-./]{0,100}$').hasMatch(p) &&
        !p.contains('..')
    ? p
    : '/';

final class AccountService {
  AccountService(
    this.gateway,
    this.config, {
    SessionSealer? sealer,
    DateTime Function()? now,
  }) : _sealer = sealer ?? SessionSealer.ephemeral(),
       _now = now ?? DateTime.now;

  final KickGateway gateway;
  final AccountConfig config;
  final SessionSealer _sealer;
  final DateTime Function() _now;

  /// How long a sign-in lasts from its last renewal.
  static const sessionLife = Duration(days: 30);

  /// A cookie with less than this left is re-issued with a full [sessionLife]
  /// when it is used, so a viewer who keeps visiting is never signed out. Once
  /// a week rather than per request keeps the cookie from changing constantly.
  static const renewWindow = Duration(days: 7);
  static const _pendingLife = Duration(minutes: 10);
  static const _maxTokenLength = 4096;
  static const _maxMessage = 500;
  // Browsers drop a cookie over 4096 bytes, name and attributes included.
  static const _maxSealedLength = 3600;

  final _pending =
      <String, ({String verifier, String returnPath, DateTime at})>{};
  // One followed fetch per account per 30 s: Kick pages 5 channels a request.
  final _followedCache = <String, (DateTime, List<Json>)>{};
  final _recommendedCache = <String, (DateTime, List<Json>)>{};
  final _challengesCache = <String, (DateTime, List<Json>)>{};
  // Keyed by credential, not sid, so two browser tabs or devices on the same
  // Kick account share one in-flight claim. Never log this key.
  final _claims = <String, Future<Json>>{};

  /// The account a cookie value holds, or null when it is missing, forged,
  /// sealed with another key or past its end.
  Future<Account?> lookup(String? sid) async {
    if (sid == null || sid.isEmpty || sid.length > _maxSealedLength) {
      return null;
    }
    final json = await _sealer.open(sid);
    final a = json == null ? null : Account.tryFromJson(json);
    if (a == null || !_now().isBefore(a.sessionEnds!)) return null;
    return a;
  }

  /// A fresh cookie value for [a] when its sign-in is within [renewWindow] of
  /// ending, with the full [sessionLife] again; null while it has longer left.
  Future<String?> renewIfDue(Account a) async {
    final ends = a.sessionEnds;
    if (ends != null && ends.difference(_now()) > renewWindow) return null;
    a.sessionEnds = _now().add(sessionLife);
    return _issue(a);
  }

  /// The cookie value for [a]: the account, sealed. Call again after any
  /// change to it (a refreshed OAuth token), or the cookie keeps the old one.
  Future<String> _issue(Account a) async {
    a.sessionEnds ??= _now().add(sessionLife);
    final sealed = await _sealer.seal(a.toJson());
    if (sealed.length > _maxSealedLength) {
      throw const AccountError(400, 'That sign-in is too large to keep.');
    }
    return sealed;
  }

  static Json _publicUser(Json u) => {
    'id': u['id'],
    'username': u['username'],
    'slug': u['channel_slug'],
    'avatar': u['profile_picture'],
  };

  /// Signs in with a pasted `session_token`; returns the new session id.
  Future<String> signInWithToken(String raw) async {
    final token = raw.trim();
    if (token.isEmpty || token.length > _maxTokenLength) {
      throw const AccountError(400, 'That is not a session token.');
    }
    final u = await gateway.sessionUser(token); // 401/403 when Kick rejects it
    return _issue(
      Account(kind: AccountKind.token, secret: token, user: _publicUser(u)),
    );
  }

  /// The browser's next stop: Kick's consent page.
  String startOAuth(String? returnPath) {
    if (!config.oauthEnabled) {
      throw const AccountError(404, 'OAuth sign-in is not configured.');
    }
    _pending.removeWhere((_, p) => _now().difference(p.at) > _pendingLife);
    if (_pending.length >= 1000) _pending.remove(_pending.keys.first);
    final s = gateway.startOAuth();
    _pending[s.state] = (
      verifier: s.verifier,
      returnPath: safeReturnPath(returnPath),
      at: _now(),
    );
    return s.url;
  }

  /// Completes the redirect from Kick: `(session id, path to return to)`.
  Future<({String sid, String returnPath})> finishOAuth(
    String? state,
    String? code,
  ) async {
    final p = state == null ? null : _pending.remove(state);
    if (p == null ||
        code == null ||
        code.isEmpty ||
        _now().difference(p.at) > _pendingLife) {
      throw const AccountError(400, 'Sign-in expired. Try again.');
    }
    final t = await gateway.exchangeCode(code, p.verifier);
    final u = await gateway.oauthUser(t.accessToken);
    final sid = await _issue(
      Account(
        kind: AccountKind.oauth,
        secret: t.accessToken,
        refreshToken: t.refreshToken,
        expiresAt: _now().add(Duration(seconds: t.expiresInSeconds)),
        user: _publicUser(u),
      ),
    );
    return (sid: sid, returnPath: p.returnPath);
  }

  Future<void> signOut(String? sid) async {
    final a = await lookup(sid);
    _followedCache.remove(sid);
    _recommendedCache.remove(sid);
    _challengesCache.remove(sid);
    if (a == null || a.kind != AccountKind.oauth) return;
    try {
      await gateway.revoke(a.secret);
    } on Object {
      // Best effort: the session is gone here either way.
    }
  }

  Future<List<Json>> followed(String sid, Account a) async {
    if (!a.canFollowed) {
      throw const AccountError(
        403,
        'Followed channels need a session token. Sign in with one to see them.',
      );
    }
    final hit = _followedCache[sid];
    if (hit != null &&
        _now().difference(hit.$1) < const Duration(seconds: 30)) {
      return hit.$2;
    }
    final list = await gateway.followed(a.secret);
    _followedCache[sid] = (_now(), list);
    return list;
  }

  /// The viewer's personal recommendations; like [followed] they need the
  /// session token.
  Future<List<Json>> recommended(String sid, Account a) async {
    if (!a.canFollowed) {
      throw const AccountError(
        403,
        'Recommendations need a session token. Sign in with one to see them.',
      );
    }
    final hit = _recommendedCache[sid];
    if (hit != null &&
        _now().difference(hit.$1) < const Duration(seconds: 30)) {
      return hit.$2;
    }
    final list = await gateway.recommended(a.secret);
    _recommendedCache[sid] = (_now(), list);
    return list;
  }

  static const _rewardsTokenRequired =
      'Daily Rewards need a session token. Sign in with one to claim them.';

  Future<List<Json>> challenges(String sid, Account a) async {
    if (!a.canFollowed) {
      throw const AccountError(403, _rewardsTokenRequired);
    }
    final hit = _challengesCache[sid];
    if (hit != null &&
        _now().difference(hit.$1) < const Duration(seconds: 30)) {
      return hit.$2;
    }
    final list = await gateway.challenges(a.secret);
    _challengesCache[sid] = (_now(), list);
    return list;
  }

  Future<Json> claimChallenge(String sid, Account a, String challengeId) async {
    if (!a.canFollowed) {
      throw const AccountError(403, _rewardsTokenRequired);
    }
    // Keyed by credential, not sid, so two browser tabs/devices on the same
    // Kick account share one claim. Never log this key.
    final key = '${a.secret}\n$challengeId';
    final running = _claims[key];
    if (running != null) return running;
    final f = _claim(a, challengeId);
    _claims[key] = f;
    f.whenComplete(() {
      _claims.remove(key);
    }).ignore();
    try {
      return await f;
    } finally {
      // Every sid: another tab's cached "claimable" would send it into a 409.
      _challengesCache.clear();
    }
  }

  Future<Json> _claim(Account a, String challengeId) async {
    final list = await gateway.challenges(a.secret);
    final target = list.where((c) => c['id'] == challengeId).firstOrNull;
    if (target == null) {
      throw const AccountError(404, 'No such reward.');
    }
    if (target['status'] != 'claimable') {
      throw const AccountError(
        409,
        'That reward is not ready to claim, or was already claimed.',
      );
    }
    return gateway.claimChallenge(a.secret, challengeId);
  }

  /// The viewer's level and streak live behind the website session, like [followed].
  Future<Json> level(Account a) {
    _needToken(a);
    return gateway.level(a.secret);
  }

  Future<Json> streak(Account a) {
    _needToken(a);
    return gateway.streak(a.secret);
  }

  static void _needToken(Account a) {
    if (!a.canFollowed) {
      throw const AccountError(
        403,
        'Levels and streaks need a session token. Sign in with one to see them.',
      );
    }
  }

  /// Sends the message. Returns a new cookie value when sending refreshed the
  /// account's OAuth token, which the caller must set; null otherwise.
  Future<String?> sendChat(Account a, String slug, String raw) async {
    final text = raw.trim();
    if (text.isEmpty || text.length > _maxMessage) {
      throw const AccountError(
        400,
        'A message is 1 to $_maxMessage characters.',
      );
    }
    final ch = await gateway.channel(slug);
    switch (a.kind) {
      case AccountKind.token:
        await gateway.sendWithSession(a.secret, ch.chatroomId, text);
        return null;
      case AccountKind.oauth:
        final refreshed = await _refreshIfDue(a);
        await gateway.sendWithToken(a.secret, ch.userId, text);
        return refreshed ? _issue(a) : null;
    }
  }

  /// Channel points live behind the website session, like followed channels.
  Future<int> points(Account a, String slug) async {
    if (!a.canFollowed) {
      throw const AccountError(
        403,
        'Channel points need a session token. Sign in with one to use them.',
      );
    }
    return gateway.points(a.secret, slug);
  }

  Future<void> redeem(Account a, String slug, Json body) async {
    if (!a.canFollowed) {
      throw const AccountError(
        403,
        'Channel points need a session token. Sign in with one to use them.',
      );
    }
    final rewardPattern = RegExp(r'^[0-9A-Za-z]{1,64}$');
    final rawRewardId = body['reward_id'];
    if (rawRewardId is! String || !rewardPattern.hasMatch(rawRewardId)) {
      throw const AccountError(400, 'Unknown reward.');
    }
    final rawTxnId = body['transaction_id'];
    if (rawTxnId is! String || !rewardPattern.hasMatch(rawTxnId)) {
      throw const AccountError(400, 'Missing transaction id.');
    }
    final rawMessage = body['message'];
    final String? message;
    if (rawMessage == null) {
      message = null;
    } else if (rawMessage is String) {
      final trimmed = rawMessage.trim();
      if (trimmed.isEmpty) {
        message = null;
      } else if (trimmed.length > _maxMessage) {
        throw const AccountError(
          400,
          'A message is 1 to $_maxMessage characters.',
        );
      } else {
        message = trimmed;
      }
    } else {
      throw const AccountError(400, 'Expected a text message.');
    }
    await gateway.redeem(a.secret, slug, rawRewardId, rawTxnId, message);
  }

  Future<bool> _refreshIfDue(Account a) async {
    final due = a.expiresAt;
    final rt = a.refreshToken;
    if (due == null ||
        rt == null ||
        _now().isBefore(due.subtract(const Duration(minutes: 1)))) {
      return false;
    }
    final t = await gateway.refresh(rt);
    a.secret = t.accessToken;
    a.refreshToken = t.refreshToken ?? rt;
    a.expiresAt = _now().add(Duration(seconds: t.expiresInSeconds));
    return true;
  }
}
