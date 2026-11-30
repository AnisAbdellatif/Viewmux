import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:viewmux_relay/account_routes.dart';
import 'package:viewmux_relay/accounts.dart';
import 'package:viewmux_relay/relay_server.dart';
import 'package:viewmux_relay/session_seal.dart';

final class FakeGateway implements KickGateway {
  final sent = <String>[];
  var badToken = false;
  var balance = 100;

  @override
  Future<int> points(String s, String slug) async => balance;

  @override
  Future<void> redeem(
    String s,
    String slug,
    String rewardId,
    String transactionId,
    String? message,
  ) async {
    sent.add('redeem:$slug:$rewardId:$transactionId:${message ?? ''}');
    balance -= 10;
  }

  var challengeList = <Json>[];
  var claimCalls = 0;
  var challengesCalls = 0;
  Completer<Json>? claimGate;

  @override
  Future<Json> sessionUser(String s) async {
    if (badToken) throw const AccountError(401, 'Kick rejected that sign-in.');
    return {
      'id': 1,
      'username': 'viewer',
      'channel_slug': 'viewer',
      'profile_picture': null,
    };
  }

  @override
  Future<List<Json>> followed(String s) async => [
    {
      'slug': 'xqc',
      'live': true,
      'viewers': 5,
      'channel_id': 9,
      'extra': 'dropped',
    },
  ];

  @override
  Future<List<Json>> recommended(String s) async => [
    {'slug': 'adin', 'live': true, 'viewers': 7, 'thumbnail': 't', 'x': 1},
  ];

  @override
  Future<List<Json>> challenges(String s) async {
    challengesCalls++;
    return challengeList;
  }

  @override
  Future<Json> claimChallenge(String s, String challengeId) async {
    claimCalls++;
    if (claimGate != null) {
      await claimGate!.future;
    }
    return {
      'reveal_type': 'roulette',
      'winner': {'rarity': 'rare', 'card_url': 'https://x/c.png'},
    };
  }

  @override
  Future<Json> level(String s) async => {
    'level': 49,
    'progress_xp': 830,
    'xp_to_next_level': 170,
  };

  @override
  Future<Json> streak(String s) async => {
    'current_streak': 3,
    'cells': [
      {'streak_number': 1, 'status': 'claimed'},
    ],
    'recharges': 1,
    'can_recharge': true,
  };

  @override
  Future<({int chatroomId, int userId})> channel(String slug) async =>
      (chatroomId: 11, userId: 22);

  @override
  Future<void> sendWithSession(String s, int room, String t) async =>
      sent.add('session:$room:$t');

  @override
  ({String state, String verifier, String url}) startOAuth() => (
    state: 'st',
    verifier: 'vr',
    url: 'https://id.kick.com/authorize?state=st',
  );

  @override
  Future<OAuthTokens> exchangeCode(String c, String v) async =>
      (accessToken: 'at', refreshToken: 'rt', expiresInSeconds: 3600);

  @override
  Future<OAuthTokens> refresh(String r) async =>
      (accessToken: 'at2', refreshToken: 'rt2', expiresInSeconds: 3600);

  @override
  Future<Json> oauthUser(String t) async => {
    'id': 2,
    'username': 'oauthy',
    'channel_slug': null,
    'profile_picture': null,
  };

  @override
  Future<void> sendWithToken(String t, int user, String text) async =>
      sent.add('oauth:$t:$user:$text');

  @override
  Future<void> revoke(String t) async {}
}

void main() {
  test('safeReturnPath refuses anything that could leave the app', () {
    expect(safeReturnPath('/xqc'), '/xqc');
    for (final bad in [
      '//evil.com',
      'https://evil.com',
      r'/\evil',
      '/../x',
      null,
    ]) {
      expect(safeReturnPath(bad), '/', reason: '$bad');
    }
  });

  group('AccountService', () {
    const oauth = AccountConfig(
      clientId: 'id',
      clientSecret: 's',
      redirectUri: 'http://x/auth/kick/callback',
    );

    test('token sign-in allows followed; oauth does not', () async {
      final g = FakeGateway();
      final s = AccountService(g, oauth);
      final sid = await s.signInWithToken(' tok ');
      expect(
        (await s.followed(sid, (await s.lookup(sid))!)).single.keys,
        contains('slug'),
      );

      final url = s.startOAuth('/xqc');
      expect(url, contains('state=st'));
      final r = await s.finishOAuth('st', 'code');
      expect(r.returnPath, '/xqc');
      expect(
        () async => s.followed(r.sid, (await s.lookup(r.sid))!),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 403)),
      );
      final oauthAccount = (await s.lookup(r.sid))!;
      expect(
        () => s.level(oauthAccount),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 403)),
      );
      expect(
        () => s.streak(oauthAccount),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 403)),
      );
      // State is single-use.
      expect(() => s.finishOAuth('st', 'code'), throwsA(isA<AccountError>()));
    });

    test('oauth is refused when unconfigured', () {
      final s = AccountService(FakeGateway(), const AccountConfig());
      expect(() => s.startOAuth('/'), throwsA(isA<AccountError>()));
    });

    test('chat goes through the credential the account has', () async {
      final g = FakeGateway();
      final s = AccountService(g, oauth);
      final t = (await s.lookup(await s.signInWithToken('tok')))!;
      await s.sendChat(t, 'xqc', ' hi ');
      s.startOAuth('/');
      final o = (await s.lookup((await s.finishOAuth('st', 'c')).sid))!;
      await s.sendChat(o, 'xqc', 'yo');
      expect(g.sent, ['session:11:hi', 'oauth:at:22:yo']);
      expect(() => s.sendChat(o, 'xqc', ' '), throwsA(isA<AccountError>()));
    });

    test('channel points: token account reads balance and redeems; oauth is refused', () async {
      final g = FakeGateway();
      final s = AccountService(g, oauth);
      final t = (await s.lookup(await s.signInWithToken('tok')))!;
      expect(await s.points(t, 'xqc'), 100);
      await s.redeem(t, 'xqc', {
        'reward_id': '01AB',
        'transaction_id': '01CD',
        'message': ' hi ',
      });
      expect(g.sent, ['redeem:xqc:01AB:01CD:hi']);
      expect(await s.points(t, 'xqc'), 90);

      s.startOAuth('/');
      final o = (await s.lookup((await s.finishOAuth('st', 'c')).sid))!;
      expect(
        () => s.points(o, 'xqc'),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 403)),
      );
      expect(
        () =>
            s.redeem(o, 'xqc', {'reward_id': '01AB', 'transaction_id': '01CD'}),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 403)),
      );

      expect(
        () =>
            s.redeem(t, 'xqc', {'reward_id': '../x', 'transaction_id': '01CD'}),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 400)),
      );

      final longMsg = 'a' * 501;
      expect(
        () => s.redeem(t, 'xqc', {
          'reward_id': '01AB',
          'transaction_id': '01CD',
          'message': longMsg,
        }),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 400)),
      );
    });

    test('a sign-in ends after its lifetime unless it is renewed', () async {
      var now = DateTime(2026);
      final s = AccountService(FakeGateway(), oauth, now: () => now);
      final sid = await s.signInWithToken('tok');
      now = now.add(AccountService.sessionLife - const Duration(minutes: 1));
      expect(await s.lookup(sid), isNotNull);
      now = now.add(const Duration(minutes: 2));
      expect(await s.lookup(sid), isNull);
    });

    test(
      'a sign-in with under a week left is renewed for a full term',
      () async {
        var now = DateTime(2026);
        final s = AccountService(FakeGateway(), oauth, now: () => now);
        final sid = await s.signInWithToken('tok');

        // Plenty left: the same cookie stays.
        now = now.add(const Duration(days: 20));
        expect(await s.renewIfDue((await s.lookup(sid))!), isNull);

        // Inside the last week: a new cookie, good for another full term.
        now = now.add(const Duration(days: 4));
        final renewed = await s.renewIfDue((await s.lookup(sid))!);
        expect(renewed, isNotNull);
        now = now.add(AccountService.sessionLife - const Duration(days: 1));
        expect(await s.lookup(sid), isNull);
        expect((await s.lookup(renewed))?.secret, 'tok');
      },
    );

    test('a restart keeps the session when the key is the same', () async {
      const key = 'a-long-enough-session-key';
      final a = AccountService(
        FakeGateway(),
        oauth,
        sealer: SessionSealer(key),
      );
      final sid = await a.signInWithToken('secret-token');
      expect(sid, isNot(contains('secret-token')));

      final b = AccountService(
        FakeGateway(),
        oauth,
        sealer: SessionSealer(key),
      );
      expect((await b.lookup(sid))?.secret, 'secret-token');

      final other = AccountService(
        FakeGateway(),
        oauth,
        sealer: SessionSealer('another-long-enough-key'),
      );
      expect(await other.lookup(sid), isNull);
      // No key set: a fresh random one, so a restart signs out.
      expect(await AccountService(FakeGateway(), oauth).lookup(sid), isNull);
    });

    test('a changed or cut-off cookie is refused', () async {
      final s = AccountService(
        FakeGateway(),
        oauth,
        sealer: SessionSealer('a-long-enough-session-key'),
      );
      final sid = await s.signInWithToken('tok');
      final flipped =
          sid.substring(0, sid.length - 2) +
          (sid.endsWith('A') ? 'B' : 'A') +
          sid.substring(sid.length - 1);
      expect(await s.lookup(flipped), isNull);
      expect(await s.lookup(sid.substring(0, 20)), isNull);
      expect(await s.lookup('not base64 !!'), isNull);
      expect(await s.lookup(null), isNull);
    });

    test('claimChallenge with two concurrent calls on same account coalesces claim', () async {
      final g = FakeGateway();
      g.challengeList = [
        {'id': 'c1', 'status': 'claimable'},
      ];
      g.claimGate = Completer<Json>();
      final s = AccountService(g, oauth);
      final sid1 = await s.signInWithToken('tok');
      final sid2 = await s.signInWithToken('tok');
      final a1 = (await s.lookup(sid1))!;
      final a2 = (await s.lookup(sid2))!;

      final f1 = s.claimChallenge(sid1, a1, 'c1');
      final f2 = s.claimChallenge(sid2, a2, 'c1');

      g.claimGate!.complete({'ok': true});
      final (r1, r2) = (await f1, await f2);
      expect(r1['reveal_type'], 'roulette');
      expect(r2['reveal_type'], 'roulette');
      expect(g.claimCalls, 1);
    });

    test('claimChallenge on claimed challenge throws 409', () async {
      final g = FakeGateway();
      g.challengeList = [
        {'id': 'c1', 'status': 'claimed'},
      ];
      final s = AccountService(g, oauth);
      final sid = await s.signInWithToken('tok');
      final a = (await s.lookup(sid))!;

      expect(
        () => s.claimChallenge(sid, a, 'c1'),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 409)),
      );
      expect(g.claimCalls, 0);
    });

    test('claimChallenge on unknown id throws 404', () async {
      final g = FakeGateway();
      g.challengeList = [
        {'id': 'c1', 'status': 'claimable'},
      ];
      final s = AccountService(g, oauth);
      final sid = await s.signInWithToken('tok');
      final a = (await s.lookup(sid))!;

      expect(
        () => s.claimChallenge(sid, a, 'unknown'),
        throwsA(isA<AccountError>().having((e) => e.status, 'status', 404)),
      );
      expect(g.claimCalls, 0);
    });

    test('OAuth accounts cannot access rewards (403)', () async {
      final g = FakeGateway();
      final s = AccountService(g, oauth);
      s.startOAuth('/xqc');
      final r = await s.finishOAuth('st', 'code');
      final a = (await s.lookup(r.sid))!;

      for (final fn in [
        () => s.challenges(r.sid, a),
        () => s.claimChallenge(r.sid, a, 'c1'),
      ]) {
        expect(
          fn,
          throwsA(
            isA<AccountError>()
                .having((e) => e.status, 'status', 403)
                .having(
                  (e) => e.message,
                  'message',
                  'Daily Rewards need a session token. Sign in with one to claim them.',
                ),
          ),
        );
      }
    });

    test(
      'challenges cached within 30 s and invalidated after a claim',
      () async {
        var now = DateTime(2026);
        final g = FakeGateway();
        g.challengeList = [
          {'id': 'c1', 'status': 'claimable'},
        ];
        final s = AccountService(g, oauth, now: () => now);
        final sid = await s.signInWithToken('tok');
        final a = (await s.lookup(sid))!;

        await s.challenges(sid, a);
        expect(g.challengesCalls, 1);

        now = now.add(const Duration(seconds: 10));
        await s.challenges(sid, a);
        expect(g.challengesCalls, 1);

        await s.claimChallenge(sid, a, 'c1');
        expect(g.challengesCalls, 2);

        await s.challenges(sid, a);
        expect(g.challengesCalls, 3);
      },
    );
  });

  group('AccountRoutes over HTTP', () {
    late RelayServer server;
    late HttpClient http;
    late FakeGateway gateway;
    const origin = 'http://localhost:8080';

    setUp(() async {
      gateway = FakeGateway();
      final config = const RelayConfig(host: '127.0.0.1', port: 0);
      final routes = AccountRoutes(
        AccountService(gateway, const AccountConfig()),
        config,
        log: (_) {},
      );
      server = RelayServer(config, log: (_) {}, extraRoutes: routes.handle);
      await server.start();
      http = HttpClient();
    });
    tearDown(() async {
      http.close(force: true);
      await server.stop();
    });

    Future<(int, Map<String, dynamic>, HttpHeaders)> call(
      String method,
      String path, {
      Object? body,
      String? cookie,
      String? from = origin,
    }) async {
      final req = await http.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${server.port}$path'),
      );
      if (from != null) req.headers.set('origin', from);
      if (cookie != null) req.headers.set('cookie', cookie);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close();
      final text = await utf8.decoder.bind(res).join();
      return (
        res.statusCode,
        text.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(text) as Map<String, dynamic>,
        res.headers,
      );
    }

    test('sign in, list followed, chat, sign out', () async {
      final (s, b, h) = await call(
        'POST',
        '/auth/token',
        body: {'token': 'tok'},
      );
      expect(s, 200);
      expect(b['canFollowed'], isTrue);
      expect(h.value('access-control-allow-credentials'), 'true');
      final set = h['set-cookie']!.single;
      expect(set, allOf(contains('HttpOnly'), contains('SameSite=Lax')));
      expect(set, isNot(contains('tok')));
      final cookie = set.split(';').first;

      final me = await call('GET', '/auth/me', cookie: cookie);
      expect(me.$2['user']['username'], 'viewer');

      final f = await call('GET', '/followed', cookie: cookie);
      expect((f.$2['channels'] as List).single, {
        'slug': 'xqc',
        'live': true,
        'viewers': 5,
      });

      final r = await call('GET', '/recommended', cookie: cookie);
      expect((r.$2['channels'] as List).single, {
        'slug': 'adin',
        'live': true,
        'viewers': 7,
        'thumbnail': 't',
      });

      final lvl = await call('GET', '/gamification/level', cookie: cookie);
      expect(lvl.$1, 200);
      expect(lvl.$2['level'], {
        'level': 49,
        'progress_xp': 830,
        'xp_to_next_level': 170,
      });

      final stk = await call('GET', '/gamification/streak', cookie: cookie);
      expect(stk.$1, 200);
      expect(stk.$2['streak'], {
        'current_streak': 3,
        'cells': [
          {'streak_number': 1, 'status': 'claimed'},
        ],
        'recharges': 1,
        'can_recharge': true,
      });

      expect(
        (await call(
          'POST',
          '/chat/xqc',
          body: {'content': 'hi'},
          cookie: cookie,
        )).$1,
        200,
      );
      expect(gateway.sent, ['session:11:hi']);

      // Sign-out clears the browser's cookie. The server keeps nothing, so a
      // copy of the old value stays valid until it ends or the key changes.
      final out = await call('POST', '/auth/logout', cookie: cookie);
      expect(out.$3['set-cookie']!.single, contains('Max-Age=0'));
      expect((await call('GET', '/followed')).$1, 401);
      expect((await call('GET', '/recommended')).$1, 401);
    });

    test(
      'points routes: get balance, redeem, unauthenticated and bad slug',
      () async {
        final (s, _, h) = await call(
          'POST',
          '/auth/token',
          body: {'token': 'tok'},
        );
        expect(s, 200);
        final cookie = h['set-cookie']!.single.split(';').first;

        final pts = await call('GET', '/points/xqc', cookie: cookie);
        expect(pts.$1, 200);
        expect(pts.$2, {'points': 100});

        final red = await call(
          'POST',
          '/points/xqc/redeem',
          body: {
            'reward_id': '01AB',
            'transaction_id': '01CD',
            'message': 'hi',
          },
          cookie: cookie,
        );
        expect(red.$1, 200);
        expect(red.$2, {'ok': true});

        expect((await call('GET', '/points/xqc')).$1, 401);
        expect(
          (await call(
            'POST',
            '/points/xqc/redeem',
            body: {'reward_id': '01AB', 'transaction_id': '01CD'},
          )).$1,
          401,
        );

        expect((await call('GET', '/points/a%20b', cookie: cookie)).$1, 404);
      },
    );

    test(
      '11 redeem POSTs with the same cookie yield 429 on the 11th',
      () async {
        final (s, _, h) = await call(
          'POST',
          '/auth/token',
          body: {'token': 'tok'},
        );
        expect(s, 200);
        final cookie = h['set-cookie']!.single.split(';').first;

        for (var i = 0; i < 10; i++) {
          final r = await call(
            'POST',
            '/points/xqc/redeem',
            body: {'reward_id': '01AB', 'transaction_id': '01CD$i'},
            cookie: cookie,
          );
          expect(r.$1, 200);
        }
        final eleventh = await call(
          'POST',
          '/points/xqc/redeem',
          body: {'reward_id': '01AB', 'transaction_id': '01CD10'},
          cookie: cookie,
        );
        expect(eleventh.$1, 429);
        expect(eleventh.$2['error'], 'Slow down: too many redeems.');
      },
    );

    test('anonymous callers get 401, bad origins get 403', () async {
      expect((await call('GET', '/followed')).$1, 401);
      expect((await call('GET', '/gamification/level')).$1, 401);
      expect((await call('GET', '/gamification/streak')).$1, 401);
      expect((await call('POST', '/chat/xqc', body: {'content': 'x'})).$1, 401);
      expect((await call('GET', '/auth/me', from: 'http://evil.com')).$1, 403);
      expect((await call('GET', '/auth/me')).$2['user'], isNull);
    });

    test('a token Kick rejects signs nobody in', () async {
      gateway.badToken = true;
      final r = await call('POST', '/auth/token', body: {'token': 'nope'});
      expect(r.$1, 401);
      expect(r.$3['set-cookie'], isNull);
    });

    test('rewards routes: challenges, level, claim', () async {
      gateway.challengeList = [
        {'id': 'c1', 'status': 'claimable'},
      ];
      final (_, _, h) = await call(
        'POST',
        '/auth/token',
        body: {'token': 'tok'},
      );
      final cookie = h['set-cookie']!.single.split(';').first;

      final ch = await call('GET', '/rewards/challenges', cookie: cookie);
      expect(ch.$1, 200);
      expect((ch.$2['challenges'] as List).single['id'], 'c1');

      final cl = await call(
        'POST',
        '/rewards/challenges/c1/claim',
        cookie: cookie,
      );
      expect(cl.$1, 200);
      expect(cl.$2['claim']['reveal_type'], 'roulette');

      // POST /rewards/challenges/bad%2Fid/claim -> 404
      expect(
        (await call(
          'POST',
          '/rewards/challenges/bad%2Fid/claim',
          cookie: cookie,
        )).$1,
        404,
      );

      // GET /rewards/challenges without cookie -> 401
      expect((await call('GET', '/rewards/challenges')).$1, 401);
    });
  });
}
