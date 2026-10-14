import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/chat_engine/chat_engine.dart';

import 'support/fjs_library.dart';

/// A stand-in for core.js: `createChatSession(o)` returns the object [body]
/// describes, with the options `o`, its `host`, and `emit` (= `o.onOps`) in
/// scope.
String core(String body) =>
    '''
globalThis.BetterChatCore = {
  createChatSession(o) {
    const host = o.host, emit = o.onOps;
    return { $body };
  },
};''';

Future<ChatEngine> engine(
  List<String> scripts, {
  ChatHostPolicy policy = const ChatHostPolicy.allowingLoopback(),
  KickFeedConnector connectFeed = FakeFeed.unused,
}) => ChatEngine.create(
  scripts: scripts,
  policy: policy,
  requestTimeout: const Duration(seconds: 3),
  connectFeed: connectFeed,
);

/// Stands in for kicksdk's `connectChat`: the test calls its callbacks
/// itself.
final class FakeFeed {
  KickFeedTarget? target;
  void Function(Map<String, dynamic> event)? onEvent;
  void Function(bool connected, List<String> subscribed)? onState;
  void Function(ChatDrop drop)? onDropInfo;
  void Function(Object error, StackTrace stack)? onError;
  var closes = 0;

  /// For engines whose scripts never open the feed: no test reaches Kick.
  static KickFeedConnection unused(
    KickFeedTarget target, {
    required void Function(Map<String, dynamic> event) onEvent,
    required void Function(bool connected, List<String> subscribed) onState,
    required void Function(ChatDrop drop) onDropInfo,
    required void Function(Object error, StackTrace stack) onError,
  }) => throw StateError('This test does not expect the Kick feed');

  KickFeedConnection connect(
    KickFeedTarget target, {
    required void Function(Map<String, dynamic> event) onEvent,
    required void Function(bool connected, List<String> subscribed) onState,
    required void Function(ChatDrop drop) onDropInfo,
    required void Function(Object error, StackTrace stack) onError,
  }) {
    this.target = target;
    this.onEvent = onEvent;
    this.onState = onState;
    this.onDropInfo = onDropInfo;
    this.onError = onError;
    return (
      chatFeed: 'chatrooms.${target.chatroomId}.v2',
      close: () => closes++,
    );
  }
}

/// Every op the engine emits, flattened out of their batches.
List<Object?> collect(ChatEngine chat) {
  final ops = <Object?>[];
  chat.ops.listen(ops.addAll);
  return ops;
}

Future<void> until(bool Function() condition, {String? reason}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting${reason == null ? '' : ' for $reason'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  setUpAll(() async {
    if (fjsUnavailable == null) await loadFjs();
  });

  group('ChatEngine', skip: fjsUnavailable, () {
    test('scripts share one global scope, the way <script> tags do', () async {
      final chat = await engine([
        'var shared = 41; function bump(x) { return x + 1; }'
            ' var topThis = this === globalThis;',
        // The UMD wrapper BetterChat's scripts use.
        '(function (root) { root.BetterChatCore = { createChatSession(o) {'
            ' return { start() { o.onOps([{ v: bump(shared), topThis,'
            ' w: typeof window, u: typeof URLSearchParams, raw: typeof fjs,'
            ' g: [typeof fetch, typeof WebSocket, typeof setTimeout],'
            ' h: Object.keys(o.host).sort(), slug: o.slug }]); } };'
            ' } }; })(typeof self !== "undefined" ? self : this);',
      ]);
      addTearDown(chat.dispose);
      final ops = collect(chat);
      await chat.start({'slug': 'xqc'});
      await until(() => ops.isNotEmpty);
      expect(ops, [
        {
          'v': 42,
          'topThis': true,
          'w': 'object',
          // URL/URLSearchParams come from fjs's `url` builtin.
          'u': 'function',
          // The raw bridge is hidden behind the host object...
          'raw': 'undefined',
          // ...and the host's functions are not globals: settings.js tests
          // `typeof fetch` to tell a browser from this engine.
          'g': ['undefined', 'undefined', 'undefined'],
          'h': ['WebSocket', 'clearTimeout', 'fetch', 'now', 'setTimeout'],
          'slug': 'xqc',
        },
      ]);
    });

    test('timers fire in order, and a cleared one never does', () async {
      final chat = await engine([
        core('''
          start() {
            host.setTimeout(() => emit(['b']), 40);
            host.setTimeout((x) => emit([x]), 10, 'a');
            const t = host.setTimeout(() => emit(['cleared']), 20);
            host.clearTimeout(t);
            host.setTimeout(() => emit(['done']), 80);
          }
        '''),
      ]);
      addTearDown(chat.dispose);
      final ops = collect(chat);
      await chat.start({});
      await until(() => ops.contains('done'));
      expect(ops, ['a', 'b', 'done']);
    });

    test('now() is the wall clock', () async {
      final chat = await engine([core('start() { emit([host.now()]); }')]);
      addTearDown(chat.dispose);
      final ops = collect(chat);
      final before = DateTime.now().millisecondsSinceEpoch;
      await chat.start({});
      await until(() => ops.isNotEmpty);
      expect(ops.single as int, greaterThanOrEqualTo(before));
    });

    group('fetch', () {
      late HttpServer server;
      final userAgents = <String?>[];

      setUp(() async {
        userAgents.clear();
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          userAgents.add(request.headers.value(HttpHeaders.userAgentHeader));
          switch (request.uri.path) {
            case '/redirect':
              await request.response.redirect(
                Uri.parse('http://example.com/elsewhere'),
              );
            case '/missing':
              request.response.statusCode = 404;
              await request.response.close();
            default:
              request.response.headers.contentType = ContentType.json;
              request.response.write(
                jsonEncode({
                  'path': request.uri.path,
                  'method': request.method,
                }),
              );
              await request.response.close();
          }
        });
      });

      tearDown(() => server.close(force: true));

      String url(String path) => 'http://127.0.0.1:${server.port}$path';

      test('goes through dart:io with the honest User-Agent', () async {
        final chat = await engine([
          core('''
            async start() {
              const res = await host.fetch(o.url, { headers: { 'User-Agent': 'Chrome' } });
              emit([{ ok: res.ok, status: res.status, body: await res.json() }]);
              const missing = await host.fetch(o.missing);
              emit([{ ok: missing.ok, status: missing.status }]);
            }
          '''),
        ]);
        addTearDown(chat.dispose);
        final ops = collect(chat);
        await chat.start({'url': url('/api/x'), 'missing': url('/missing')});
        await until(() => ops.length == 2);
        expect(ops, [
          {
            'ok': true,
            'status': 200,
            'body': {'path': '/api/x', 'method': 'GET'},
          },
          {'ok': false, 'status': 404},
        ]);
        expect(userAgents, ['Viewmux/1.0', 'Viewmux/1.0']);
      });

      test('refuses hosts off the allow-list without connecting', () async {
        final chat = await engine(
          [
            core('''
              async start() {
                for (const u of o.urls) {
                  try { await host.fetch(u); emit(['allowed ' + u]); }
                  catch (e) { emit([e instanceof TypeError]); }
                }
              }
            '''),
          ],
          // The real policy: loopback is not on it.
          policy: const ChatHostPolicy(),
        );
        addTearDown(chat.dispose);
        final ops = collect(chat);
        await chat.start({
          'urls': [
            url('/api'),
            'https://example.com/',
            'http://kick.com/api/v2/channels/x',
            'https://kick.com.evil.test/',
            'https://user:pw@kick.com/',
            '/defaults.json',
          ],
        });
        await until(() => ops.length == 6);
        expect(ops, List.filled(6, true));
        expect(userAgents, isEmpty);
      });

      test('a redirect off the allow-list is refused', () async {
        final chat = await engine([
          core('''
            async start() {
              try { await host.fetch(o.url); emit(['followed']); }
              catch (e) { emit([String(e.message)]); }
            }
          '''),
        ]);
        addTearDown(chat.dispose);
        final ops = collect(chat);
        await chat.start({'url': url('/redirect')});
        await until(() => ops.isNotEmpty);
        expect(ops.single, contains('example.com'));
      });
    });

    test('WebSocket round-trips through a dart:io socket', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      String? userAgent;
      server.listen((request) async {
        userAgent = request.headers.value(HttpHeaders.userAgentHeader);
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((data) => socket.add('echo:$data'));
      });

      final chat = await engine([
        core('''
          start() {
            const ws = new host.WebSocket(o.url);
            emit([ws.readyState]);
            ws.onopen = () => { emit([ws.readyState]); ws.send('hi'); };
            ws.onmessage = (e) => { emit([e.data]); ws.close(1000); };
            ws.onclose = (e) => emit([{ code: e.code, state: ws.readyState }]);
          }
        '''),
      ]);
      addTearDown(chat.dispose);
      final ops = collect(chat);
      await chat.start({'url': 'ws://127.0.0.1:${server.port}/app'});
      await until(() => ops.length == 4);
      expect(ops, [
        0,
        1,
        'echo:hi',
        {'code': 1000, 'state': 3},
      ]);
      expect(userAgent, 'Viewmux/1.0');
    });

    test('a refused WebSocket errors, then closes, like a browser', () async {
      final chat = await engine([
        core('''
          start() {
            const ws = new host.WebSocket('wss://example.com/socket');
            ws.onerror = () => emit(['error']);
            ws.onclose = (e) => emit([e.code]);
          }
        '''),
      ]);
      addTearDown(chat.dispose);
      final ops = collect(chat);
      await chat.start({});
      await until(() => ops.length == 2);
      expect(ops, ['error', 1006]);
    });

    group('a WebSocket to the Kick feed', () {
      // Opens the feed and reports everything it says, as ops. Answers
      // relay:subscribed with a ping, and the pong by closing.
      final feedCore = core('''
        start() {
          const ws = new host.WebSocket(o.url);
          ws.onopen = () => emit(['open']);
          ws.onerror = () => emit(['error']);
          ws.onmessage = (e) => {
            const frame = JSON.parse(e.data);
            emit([frame]);
            if (frame.event === 'relay:subscribed') {
              ws.send(JSON.stringify({ event: 'relay:ping' }));
            }
            if (frame.event === 'relay:pong') ws.close();
          };
          ws.onclose = (e) => emit([{ closed: e.code, state: ws.readyState }]);
        }
      ''');

      test('is kicksdk\'s feed in relay frames, not a socket', () async {
        final feed = FakeFeed();
        final chat = await engine([feedCore], connectFeed: feed.connect);
        addTearDown(chat.dispose);
        final ops = collect(chat);
        await chat.start({'url': '$kickFeedUrl?chatroom=668&channel=4'});
        await until(() => ops.length == 2, reason: 'open and connected');
        expect(feed.target, (chatroomId: 668, channelId: 4));

        feed.onEvent!({
          'channel': 'chatrooms.668.v2',
          'name': r'App\Events\ChatMessageEvent',
          'data': '{"id":"m-1","content":"hi"}',
          'event': {'type': 'chat_message'},
        });
        feed.onState!(true, ['chatrooms.668.v2', 'chatrooms.668']);
        await until(() => ops.length == 6, reason: 'the close');
        expect(ops, [
          'open',
          {'event': 'relay:connected'},
          {
            'event': r'App\Events\ChatMessageEvent',
            'channel': 'chatrooms.668.v2',
            'data': '{"id":"m-1","content":"hi"}',
          },
          {'event': 'relay:subscribed'},
          {'event': 'relay:pong'},
          // close() without a code, as FeedRelay calls it: a browser says
          // 1005. Reported, because FeedRelay reconnects from onclose.
          {'closed': 1005, 'state': 3},
        ]);
        expect(feed.closes, 1);

        // kicksdk reporting after the close reaches nobody.
        feed.onState!(false, const []);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(ops, hasLength(6));
      });

      test('drops and kicksdk\'s errors are log lines, not frames', () async {
        final feed = FakeFeed();
        final chat = await engine([feedCore], connectFeed: feed.connect);
        addTearDown(chat.dispose);
        final ops = collect(chat);
        final logs = <ChatEngineLog>[];
        chat.logs.listen(logs.add);
        await chat.start({'url': '$kickFeedUrl?chatroom=668'});
        await until(() => ops.length == 2, reason: 'open and connected');

        feed.onDropInfo!(
          const ChatDrop('socket closed', retryIn: Duration(seconds: 2)),
        );
        // Kick refused this client: kicksdk waits minutes, then comes back as
        // a new one. The chat is silent meanwhile, so it is worth a warning.
        feed.onDropInfo!(
          const ChatDrop(
            'Kick disconnected: 3501 banned',
            code: 3501,
            terminal: true,
            retryIn: Duration(minutes: 5),
          ),
        );
        feed.onError!(StateError('token refresh failed'), StackTrace.current);
        await until(() => logs.length == 3, reason: 'three log lines');
        expect(logs.map((l) => l.level), ['info', 'warn', 'error']);
        expect(logs[0].message, contains('socket closed'));
        expect(logs[1].message, allOf(contains('3501'), contains('terminal')));
        expect(logs[2].message, contains('token refresh failed'));
        // The core hears nothing of it: the drop's relay:unsubscribed comes
        // from onState, and the socket stays open.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(ops, hasLength(2));
      });

      test('a malformed feed URL fails like a refused socket', () async {
        final feed = FakeFeed();
        final chat = await engine([feedCore], connectFeed: feed.connect);
        addTearDown(chat.dispose);
        final ops = collect(chat);
        await chat.start({'url': '$kickFeedUrl?channel=4'});
        await until(() => ops.length == 2);
        expect(ops, [
          'error',
          {'closed': 1006, 'state': 3},
        ]);
        expect(feed.target, isNull);
      });

      test('a connector that throws fails like a refused socket', () async {
        final chat = await engine([feedCore]);
        addTearDown(chat.dispose);
        final ops = collect(chat);
        await chat.start({'url': '$kickFeedUrl?chatroom=668'});
        await until(() => ops.length == 2);
        expect(ops, [
          'error',
          {'closed': 1006, 'state': 3},
        ]);
      });

      test('dispose lets go of kicksdk\'s connection', () async {
        final feed = FakeFeed();
        final chat = await engine([feedCore], connectFeed: feed.connect);
        final ops = collect(chat);
        await chat.start({'url': '$kickFeedUrl?chatroom=668'});
        await until(() => ops.length == 2);
        expect(feed.target, (chatroomId: 668, channelId: null));
        await chat.dispose();
        expect(feed.closes, 1);
        await chat.dispose();
        expect(feed.closes, 1);
      });
    });

    test('calls resolve with the core\'s result, or reject', () async {
      final chat = await engine([
        core('''
          start() {},
          async userCard(name) { return { name, badges: ['vip'] }; },
          stop() { throw new Error('nope'); },
        '''),
        'globalThis.Settings = { sanitize(raw) { return { ...raw, clean: true }; } };',
      ]);
      addTearDown(chat.dispose);
      await expectLater(
        chat.userCard('xqc'),
        throwsA(
          isA<ChatEngineException>().having(
            (e) => e.message,
            'message',
            contains('call start first'),
          ),
        ),
      );
      expect(
        await chat.callGlobal('Settings', 'sanitize', [
          {'a': 1},
        ]),
        {'a': 1, 'clean': true},
      );
      await chat.start({});
      expect(await chat.userCard('xqc'), {
        'name': 'xqc',
        'badges': ['vip'],
      });
      await expectLater(
        chat.stop(),
        throwsA(
          isA<ChatEngineException>().having(
            (e) => e.message,
            'message',
            contains('nope'),
          ),
        ),
      );
      await expectLater(
        chat.updateSettings({}),
        throwsA(isA<ChatEngineException>()),
      );
    });

    test('a script that fails to load says which one', () async {
      await expectLater(
        engine(['var ok = 1;', 'this is not javascript']),
        throwsA(
          isA<ChatEngineException>().having(
            (e) => e.message,
            'message',
            contains('script 2 of 2'),
          ),
        ),
      );
    });

    test(
      'a throwing callback is logged and later events still arrive',
      () async {
        final chat = await engine([
          core('''
          start() {
            host.setTimeout(() => { throw new Error('boom'); }, 5);
            Promise.reject(new Error('unhandled'));
            host.setTimeout(() => emit(['after']), 30);
          }
        '''),
        ]);
        addTearDown(chat.dispose);
        final logs = <String>[];
        chat.logs.listen((l) => logs.add(l.message));
        final ops = collect(chat);
        await chat.start({});
        await until(() => ops.isNotEmpty);
        expect(ops, ['after']);
        expect(logs.join('\n'), contains('boom'));
      },
    );

    test('dispose closes sockets, timers, fetches and the runtime', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final socketClosed = Completer<void>();
      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen(null, onDone: socketClosed.complete);
      });
      // A raw socket for the fetch, so the test sees the client hang up.
      final tarpit = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(tarpit.close);
      final fetchArrived = Completer<void>();
      final fetchClosed = Completer<void>();
      tarpit.listen((connection) {
        connection.listen(
          (_) => fetchArrived.isCompleted ? null : fetchArrived.complete(),
          onDone: fetchClosed.complete,
          onError: (_) => fetchClosed.complete(),
        );
      });

      final chat = await engine([
        core('''
          start() {
            const ws = new host.WebSocket(o.ws);
            ws.onopen = () => emit(['open']);
            host.fetch(o.http).then(() => emit(['fetched']));
            host.setTimeout(() => emit(['timer']), 300);
          }
        '''),
      ]);
      final ops = <Object?>[];
      var opsDone = false;
      chat.ops.listen(ops.addAll, onDone: () => opsDone = true);
      await chat.start({
        'ws': 'ws://127.0.0.1:${server.port}/app',
        'http': 'http://127.0.0.1:${tarpit.port}/slow',
      });
      await fetchArrived.future.timeout(const Duration(seconds: 3));
      await until(() => ops.contains('open'));

      await chat.dispose();
      expect(chat.isDisposed, isTrue);
      await until(() => opsDone, reason: 'the op stream to close');

      await socketClosed.future.timeout(const Duration(seconds: 3));
      await fetchClosed.future.timeout(const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(ops, ['open'], reason: 'no timer or fetch after dispose');
      await expectLater(chat.start({}), throwsA(isA<ChatEngineException>()));
      // A second dispose is harmless.
      await chat.dispose();
    });
  });
}
