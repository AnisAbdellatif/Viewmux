import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/repositories/kick_chat_repository.dart';
import 'package:viewmux/data/services/chat_engine/chat_engine.dart';
import 'package:viewmux/domain/models/kick_chat.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_reducer.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_state.dart';

import 'support/fjs_library.dart';

/// Kick's feed as the test drives it: kicksdk's `connectChat` callbacks,
/// called by hand. Nothing reaches Kick.
final class _FakeFeed {
  KickFeedTarget? target;
  void Function(Map<String, dynamic> event)? onEvent;
  void Function(bool connected, List<String> subscribed)? onState;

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
    return (chatFeed: 'chatrooms.${target.chatroomId}.v2', close: () {});
  }
}

/// The vendored BetterChat core, as the app loads it.

const _fixtures = 'test/fixtures/betterchat';

/// The asset bundle, read straight from the repository.
final class _DiskAssets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(await File(key).readAsBytes());
}

Map<String, String> _version(String path) => {
  for (final line in File(path).readAsLinesSync())
    if (line.split('=') case [final key, final value]) key: value,
};

void main() {
  test('the vendored core speaks the protocol this build draws', () {
    // A sync that brings in a new protocol fails here, before the app would
    // refuse it at runtime.
    expect(
      _version('assets/betterchat/VERSION')['protocol'],
      '$chatProtocolVersion',
    );
    final core = File('assets/betterchat/core.js').readAsStringSync();
    expect(
      RegExp(r'const CORE_PROTOCOL_VERSION = (\d+);').firstMatch(core)?[1],
      '$chatProtocolVersion',
    );
    // The golden scenarios came from the same BetterChat.
    expect(
      _version('$_fixtures/VERSION')['sha256'],
      _version('assets/betterchat/VERSION')['sha256'],
    );
  });

  group('the vendored core in a real engine', skip: fjsUnavailable, () {
    setUpAll(loadFjs);

    late HttpServer kick;
    late _FakeFeed feed;
    // The pin in Kick's fixture ran out in September 2026; with a real clock
    // the core would rightly report no pin. Moved a year out, it stays.
    const pinExpires = '2099-01-01T00:00:00.000000Z';

    setUp(() async {
      feed = _FakeFeed();
      kick = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      kick.listen((request) async {
        final fixture = switch (request.uri.path) {
          '/api/v2/channels/xqc' => 'channel.json',
          '/api/v2/channels/668/messages' => 'history.json',
          _ => null,
        };
        if (fixture == null) {
          request.response.statusCode = 404;
        } else {
          var body = File('$_fixtures/kick/$fixture').readAsStringSync();
          if (fixture == 'history.json') {
            final json = jsonDecode(body) as Map<String, Object?>;
            ((json['data']! as Map)['pinned_message']! as Map)['finish_at'] =
                pinExpires;
            body = jsonEncode(json);
          }
          request.response.headers.contentType = ContentType.json;
          request.response.write(body);
        }
        await request.response.close();
      });
    });

    tearDown(() => kick.close(force: true));

    KickChatRepository repository() => KickChatRepository(
      assets: _DiskAssets(),
      policy: const ChatHostPolicy.allowingLoopback(),
      configOverrides: {'kickApiBase': 'http://127.0.0.1:${kick.port}/api/v2'},
      // The feed is the app's own (realtimeUrl is kickFeedUrl), with a fake
      // standing in for kicksdk underneath.
      connectFeed: feed.connect,
    );

    test('opens with BetterChat\'s defaults, sanitized', () async {
      final session = await repository().open();
      addTearDown(session.dispose);
      expect(session.settings['historyLimit'], 100);
      expect(session.settings['deletedMessages'], 'gray');
      expect(session.viewSettings.fontFamilies, contains('monospace'));
      expect(session.config['realtimeUrl'], kickFeedUrl);
      expect(session.config.keys, isNot(contains('pusherAppKey')));
    });

    test('joins the way the golden join scenario says', () async {
      final session = await repository().open();
      addTearDown(session.dispose);
      final batches = <List<Object?>>[];
      session.ops.listen(batches.add);

      await session.start('xqc');
      Future<void> batchCount(int n) async {
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (batches.length < n) {
          if (DateTime.now().isAfter(deadline)) fail('Not $n in $batches');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      // The fourth batch is the socket opening: waiting for Kick.
      await batchCount(4);
      expect(feed.target, (chatroomId: 668, channelId: 668));
      feed.onState!(true, const ['chatrooms.668.v2', 'chatrooms.668']);
      await batchCount(5);

      final golden =
          (jsonDecode(
                File('$_fixtures/scenarios/join.expected.json')
                    .readAsStringSync(),
              ) as List)
              .cast<Map<String, Object?>>()
              .map((entry) => entry['ops'])
              .whereType<List<Object?>>()
              .toList();
      for (final op in golden[2].cast<Map<String, Object?>>()) {
        if (op['op'] == 'pin') {
          (op['pin']! as Map<String, Object?>)['expiresAt'] = pinExpires;
        }
      }
      // The joining line and status, the channel, the backfill and the pin,
      // the socket open, then Kick's confirmation through relay:subscribed:
      // op for op what BetterChat's own test recorded.
      expect(batches.toList(), golden);

      // A message from the feed, as kicksdk hands it over.
      feed.onEvent!({
        'channel': 'chatrooms.668.v2',
        'name': r'App\Events\ChatMessageEvent',
        'data': jsonEncode({
          'id': 'm-live',
          'chatroom_id': 668,
          'content': 'hi all',
          'type': 'message',
          'created_at': '2026-10-13T18:00:06+00:00',
          'sender': {
            'id': 1002,
            'username': 'bob_42',
            'slug': 'bob-42',
            'identity': {'color': '#93EBFF', 'badges': <Object?>[]},
          },
        }),
        'event': {'type': 'chat_message'},
      });
      await batchCount(golden.length + 1);

      var state = const KickChatState();
      for (final batch in batches) {
        state = reduceChatOps(state, batch);
      }
      expect(state.channelInfo?.slug, 'xqc');
      expect(state.pin?.username, 'ModMike');
      // Subscribed, to a channel that is not live.
      expect(state.status?.state, ChatConnection.offline);
      final messages = state.rows.whereType<ChatMessage>();
      expect(messages, hasLength(4));
      expect(
        (messages.last.username, messages.last.text),
        ('bob_42', 'hi all'),
      );
      expect(state.verified, contains('bob_42'));
    });

    test('a user card and history come back typed', () async {
      final session = await repository().open();
      addTearDown(session.dispose);
      session.ops.listen((_) {});
      await session.start('xqc');
      final history = await session.userHistory('ann');
      expect(history.map((h) => h.text), ['second @bob_42', 'first']);
      // No user route on the fake Kick: a 404 is "not found", not a failure.
      final (card, error) = await session.userCard('Ann');
      expect(card, isNull);
      expect(error, UserCardError.notFound);
      expect(await session.cachedUserCard('ann'), isNull);
    });
  });
}
