/// HTTP face of [AccountService]: `/auth/*`, `/followed`, `/recommended`, `/gamification/*`, `/chat/<slug>`, `/points/<slug>`, `/rewards/*`.
///
/// Auth is an HttpOnly cookie holding the sealed account, so every cross-origin call needs
/// `credentials: include` on the client and an allow-listed Origin here (CORS
/// with credentials cannot use `*`). A browser that is cross-*site* would drop
/// a Lax cookie: host the app and this server on the same site.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'accounts.dart';
import 'relay_server.dart';

const _cookieName = 'vmx_sid';
final _chatPath = RegExp(r'^/chat/([^/]+)$');
final _pointsPath = RegExp(r'^/points/([^/]+)$');
final _redeemPath = RegExp(r'^/points/([^/]+)/redeem$');
final _claimPath = RegExp(r'^/rewards/challenges/([A-Za-z0-9_-]{1,64})/claim$');

final class AccountRoutes {
  AccountRoutes(this.service, this.config, {void Function(String)? log})
    : _log = log ?? ((l) => stderr.writeln(l)),
      _tokenTries = RateLimiter(10),
      _chats = RateLimiter(20),
      _redeems = RateLimiter(10),
      _pointsReads = RateLimiter(30);

  final AccountService service;
  final RelayConfig config;
  final void Function(String) _log;

  // Per address for sign-in attempts (a token is a secret to guess), per
  // account for chat, points reads and redeems (each redeem spends points).
  final RateLimiter _tokenTries;
  final RateLimiter _chats;
  final RateLimiter _redeems;
  final RateLimiter _pointsReads;
  final _renewals = Expando<String>('renewed cookie');

  /// Whether [req] was one of ours and has been answered.
  Future<bool> handle(HttpRequest req) async {
    final path = req.uri.path;
    final mine =
        path.startsWith('/auth/') ||
        path == '/followed' ||
        path == '/recommended' ||
        path == '/gamification/level' ||
        path == '/gamification/streak' ||
        path.startsWith('/chat/') ||
        path.startsWith('/points/') ||
        path.startsWith('/rewards/');
    if (!mine) return false;
    try {
      await _route(req, path);
    } on AccountError catch (e) {
      await _json(req, e.status, {'error': e.message});
    } on Object catch (e) {
      // Type only: messages could carry a token.
      _log('accounts ${req.method} $path: ${e.runtimeType}');
      await _json(req, 502, {'error': 'Kick did not answer as expected.'});
    }
    return true;
  }

  Future<void> _route(HttpRequest req, String path) async {
    final origin = req.headers.value('origin');
    if (origin != null && !_originOk(req, origin)) {
      return _json(req, 403, {'error': 'origin not allowed'}, cors: false);
    }
    if (req.method == 'OPTIONS') {
      return _json(
        req,
        204,
        null,
        extra: {
          'access-control-allow-methods': 'GET, POST',
          'access-control-allow-headers': 'content-type',
        },
      );
    }
    final sid = _sid(req);
    final account = await service.lookup(sid);
    // Sliding sign-in: a cookie nearing its end is replaced on whatever answer
    // this request gets (logout and sign-in set their own).
    if (account != null && path != '/auth/logout') {
      final renewed = await service.renewIfDue(account);
      if (renewed != null) _renewals[req] = renewed;
    }

    switch ((req.method, path)) {
      case ('GET', '/auth/me'):
        return _json(req, 200, {
          'oauth': service.config.oauthEnabled,
          'user': account?.user,
          'kind': account?.kind.name,
          'canFollowed': account?.canFollowed ?? false,
        });
      case ('GET', '/auth/kick/login'):
        final url = service.startOAuth(req.uri.queryParameters['return']);
        return _redirect(req, url);
      case ('GET', '/auth/kick/callback'):
        return _callback(req);
      case ('POST', '/auth/token'):
        if (!_tokenTries.allow(_ip(req))) {
          throw const AccountError(429, 'Too many attempts. Wait a minute.');
        }
        final body = await _body(req);
        final newSid = await service.signInWithToken('${body['token'] ?? ''}');
        final fresh = (await service.lookup(newSid))!;
        return _json(req, 200, {
          'user': fresh.user,
          'kind': fresh.kind.name,
          'canFollowed': true,
        }, cookie: _setCookie(req, newSid));
      case ('POST', '/auth/logout'):
        await service.signOut(sid);
        return _json(req, 200, {'ok': true}, cookie: _clearCookie(req));
      case ('GET', '/followed'):
        if (account == null) throw const AccountError(401, 'Sign in first.');
        final list = await service.followed(sid!, account);
        return _json(req, 200, {
          'channels': [
            for (final c in list)
              {
                for (final k in _followedKeys)
                  if (c[k] != null) k: c[k],
              },
          ],
        });
      case ('GET', '/recommended'):
        if (account == null) throw const AccountError(401, 'Sign in first.');
        final list = await service.recommended(sid!, account);
        return _json(req, 200, {
          'channels': [
            for (final c in list)
              {
                for (final k in _recommendedKeys)
                  if (c[k] != null) k: c[k],
              },
          ],
        });
      case ('GET', '/rewards/challenges'):
        if (account == null) throw const AccountError(401, 'Sign in first.');
        return _json(req, 200, {
          'challenges': await service.challenges(sid!, account),
        });
      case ('GET', '/gamification/level'):
        if (account == null) throw const AccountError(401, 'Sign in first.');
        return _json(req, 200, {'level': await service.level(account)});
      case ('GET', '/gamification/streak'):
        if (account == null) throw const AccountError(401, 'Sign in first.');
        return _json(req, 200, {'streak': await service.streak(account)});
    }
    final claim = req.method == 'POST' ? _claimPath.firstMatch(path) : null;
    if (claim != null) {
      if (account == null) throw const AccountError(401, 'Sign in first.');
      return _json(req, 200, {
        'claim': await service.claimChallenge(sid!, account, claim.group(1)!),
      });
    }
    final points = req.method == 'GET' ? _pointsPath.firstMatch(path) : null;
    if (points != null) {
      if (account == null) throw const AccountError(401, 'Sign in first.');
      if (!_pointsReads.allow(_accountKey(account, sid!))) {
        throw const AccountError(429, 'Slow down: too many balance checks.');
      }
      final slug = parseSlug(points.group(1)!);
      if (slug == null) throw const AccountError(404, 'Unknown channel.');
      return _json(req, 200, {'points': await service.points(account, slug)});
    }
    final redeem = req.method == 'POST' ? _redeemPath.firstMatch(path) : null;
    if (redeem != null) {
      if (account == null) throw const AccountError(401, 'Sign in first.');
      if (!_redeems.allow(_accountKey(account, sid!))) {
        throw const AccountError(429, 'Slow down: too many redeems.');
      }
      final slug = parseSlug(redeem.group(1)!);
      if (slug == null) throw const AccountError(404, 'Unknown channel.');
      await service.redeem(account, slug, await _body(req));
      return _json(req, 200, {'ok': true});
    }
    final chat = req.method == 'POST' ? _chatPath.firstMatch(path) : null;
    if (chat != null) {
      if (account == null) throw const AccountError(401, 'Sign in first.');
      if (!_chats.allow(sid!)) {
        throw const AccountError(429, 'Slow down: too many messages.');
      }
      final slug = parseSlug(chat.group(1)!);
      if (slug == null) throw const AccountError(404, 'Unknown channel.');
      final body = await _body(req);
      final renewed = await service.sendChat(
        account,
        slug,
        '${body['content'] ?? ''}',
      );
      return _json(req, 200, {
        'ok': true,
      }, cookie: renewed == null ? null : _setCookie(req, renewed));
    }
    return _json(req, 404, {'error': 'not found'});
  }

  // Per Kick account, not per cookie: signing in twice must not double the allowance.
  static String _accountKey(Account a, String sid) => switch (a.user['id']) {
    final Object id => 'u$id',
    null => 's$sid',
  };

  static const _recommendedKeys = [..._followedKeys, 'thumbnail'];

  static const _followedKeys = [
    'slug',
    'username',
    'live',
    'viewers',
    'title',
    'category',
    'profile_picture',
  ];

  Future<void> _callback(HttpRequest req) async {
    final app = service.config.appOrigin;
    try {
      final q = req.uri.queryParameters;
      // Kick answers `error=access_denied` when the viewer says no.
      if (q['error'] != null) throw const AccountError(400, 'denied');
      final r = await service.finishOAuth(q['state'], q['code']);
      return await _redirect(
        req,
        '$app${r.returnPath}',
        cookie: _setCookie(req, r.sid),
      );
    } on Object catch (e) {
      _log('oauth callback: ${e is AccountError ? e.message : e.runtimeType}');
      return _redirect(req, '$app/?signin=failed');
    }
  }

  bool _originOk(HttpRequest req, String origin) {
    if (originAllowed(origin, config.allowedOrigins)) return true;
    // Same-origin POSTs carry an Origin too (the server hosting the build).
    final host = req.headers.value('host');
    final u = Uri.tryParse(origin);
    return host != null && u != null && u.authority == host;
  }

  String _ip(HttpRequest req) => clientIp(
    req.connectionInfo?.remoteAddress.address ?? '?',
    req.headers.value('x-forwarded-for'),
    trustProxy: config.trustProxy,
    hops: config.proxyHops,
  );

  String? _sid(HttpRequest req) {
    for (final c in req.cookies) {
      if (c.name == _cookieName) return c.value;
    }
    return null;
  }

  bool _https(HttpRequest req) =>
      service.config.secureCookie ||
      req.requestedUri.scheme == 'https' ||
      (config.trustProxy && req.headers.value('x-forwarded-proto') == 'https');

  String _setCookie(HttpRequest req, String sid) =>
      '$_cookieName=$sid; Path=/; HttpOnly; SameSite=Lax; '
      'Max-Age=${AccountService.sessionLife.inSeconds}${_https(req) ? '; Secure' : ''}';

  String _clearCookie(HttpRequest req) =>
      '$_cookieName=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0'
      '${_https(req) ? '; Secure' : ''}';

  Future<Json> _body(HttpRequest req) async {
    if (req.contentLength > 8192) {
      throw const AccountError(413, 'Request too large.');
    }
    final text = await utf8.decoder
        .bind(req)
        .join()
        .timeout(const Duration(seconds: 10));
    if (text.length > 8192) throw const AccountError(413, 'Request too large.');
    try {
      final j = jsonDecode(text);
      if (j is Map<String, dynamic>) return j;
    } on FormatException {
      // Falls through.
    }
    throw const AccountError(400, 'Expected a JSON object.');
  }

  Future<void> _redirect(HttpRequest req, String url, {String? cookie}) async {
    final res = req.response
      ..statusCode = 302
      ..headers.set('location', url)
      ..headers.set('cache-control', 'no-store');
    if (cookie != null) res.headers.add('set-cookie', cookie);
    await res.close();
  }

  Future<void> _json(
    HttpRequest req,
    int status,
    Object? body, {
    String? cookie,
    bool cors = true,
    Map<String, String> extra = const {},
  }) async {
    final origin = req.headers.value('origin');
    final bytes = body == null ? const <int>[] : utf8.encode(jsonEncode(body));
    final res = req.response
      ..statusCode = status
      ..headers.set('cache-control', 'no-store')
      ..contentLength = bytes.length;
    if (body != null) res.headers.contentType = ContentType.json;
    if (cors && origin != null) {
      res.headers
        ..set('access-control-allow-origin', origin)
        ..set('access-control-allow-credentials', 'true')
        ..set('vary', 'Origin');
    }
    extra.forEach(res.headers.set);
    final renewed = _renewals[req];
    final setCookie =
        cookie ?? (renewed == null ? null : _setCookie(req, renewed));
    if (setCookie != null) res.headers.add('set-cookie', setCookie);
    res.add(bytes);
    await res.close();
  }
}
