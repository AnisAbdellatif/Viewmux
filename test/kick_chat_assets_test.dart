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
    // The pin in Kick's fixture ran out in September 2026; with a real clock
    // the core would rightly report no pin. Moved a year out, it stays.
    const pinExpires = '2099-01-01T00:00:00.000000Z';

    setUp(() async {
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
      configOverrides: {
        'kickApiBase': 'http://127.0.0.1:${kick.port}/api/v2',
        // kick.js builds `wss://ws-<cluster>.pusher.com/...`; this cluster
        // turns the host into ws-denied.invalid, which the policy refuses
        // without touching the network. The test is about joining, which
        // is all REST.
        'pusherCluster': 'denied.invalid#',
      },
    );

    test('opens with BetterChat\'s defaults, sanitized', () async {
      final session = await repository().open();
      addTearDown(session.dispose);
      expect(session.settings['historyLimit'], 100);
      expect(session.settings['deletedMessages'], 'gray');
      expect(session.viewSettings.fontFamilies, contains('monospace'));
      expect(session.config['pusherAppKey'], isA<String>());
    });

    test('joins the way the golden join scenario says', () async {
      final session = await repository().open();
      addTearDown(session.dispose);
      final batches = <List<Object?>>[];
      session.ops.listen(batches.add);

      await session.start('xqc');
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!batches.any((b) => b.any((op) => (op! as Map)['op'] == 'pin'))) {
        if (DateTime.now().isAfter(deadline)) fail('No pin after $batches');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      final golden =
          (jsonDecode(
                File('$_fixtures/scenarios/join.expected.json')
                    .readAsStringSync(),
              ) as List)
              .cast<Map<String, Object?>>()
              .map((entry) => entry['ops'])
              .whereType<List<Object?>>()
              .take(3)
              .toList();
      for (final op in golden.last.cast<Map<String, Object?>>()) {
        if (op['op'] == 'pin') {
          (op['pin']! as Map<String, Object?>)['expiresAt'] = pinExpires;
        }
      }
      // The joining line and status, the channel, then the backfill and
      // the pin: op for op what BetterChat's own test recorded.
      expect(batches.take(3).toList(), golden);

      var state = const KickChatState();
      for (final batch in batches) {
        state = reduceChatOps(state, batch);
      }
      expect(state.channelInfo?.slug, 'xqc');
      expect(state.pin?.username, 'ModMike');
      expect(state.rows.whereType<ChatMessage>(), hasLength(3));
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
