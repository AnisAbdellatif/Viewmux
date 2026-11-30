import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_chat.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_state.dart';
import 'package:viewmux/web/chat/embed_moderation.dart';

void main() {
  group('parseEmbedMessage', () {
    final at = DateTime(2026, 12, 1, 12, 0);

    test('ready parses', () {
      final msg = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'ready',
        'v': 1,
      }, at);
      expect(msg, isA<EmbedReady>());
    });

    test('each action parses with expected fields kept/dropped', () {
      // timedOut keeps duration, drops text
      final timedOut = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'entry': {
          'action': 'timedOut',
          'target': 'alice',
          'moderator': 'mod1',
          'duration': '10 minutes',
          'text': 'bad text',
        },
      }, at);
      expect(timedOut, isA<EmbedModeration>());
      final toEntry = (timedOut! as EmbedModeration).entry;
      expect(toEntry.action, ModAction.timedOut);
      expect(toEntry.target, 'alice');
      expect(toEntry.moderator, 'mod1');
      expect(toEntry.duration, '10 minutes');
      expect(toEntry.text, isNull);

      // deleted drops moderator and duration, keeps text
      final deleted = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'entry': {
          'action': 'deleted',
          'target': 'alice',
          'moderator': 'mod1',
          'duration': '10 minutes',
          'text': 'deleted text',
        },
      }, at);
      expect(deleted, isA<EmbedModeration>());
      final delEntry = (deleted! as EmbedModeration).entry;
      expect(delEntry.action, ModAction.deleted);
      expect(delEntry.target, 'alice');
      expect(delEntry.moderator, isNull);
      expect(delEntry.duration, isNull);
      expect(delEntry.text, 'deleted text');

      // chatCleared drops target, moderator, duration, text
      final cleared = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'entry': {
          'action': 'chatCleared',
          'target': 'alice',
          'moderator': 'mod1',
          'duration': '10 minutes',
          'text': 'cleared text',
        },
      }, at);
      expect(cleared, isA<EmbedModeration>());
      final clEntry = (cleared! as EmbedModeration).entry;
      expect(clEntry.action, ModAction.chatCleared);
      expect(clEntry.target, isNull);
      expect(clEntry.moderator, isNull);
      expect(clEntry.duration, isNull);
      expect(clEntry.text, isNull);

      // banned keeps target, moderator; drops duration, text
      final banned = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'entry': {
          'action': 'banned',
          'target': 'alice',
          'moderator': 'mod1',
          'duration': '10 minutes',
          'text': 'bad text',
        },
      }, at);
      expect(banned, isA<EmbedModeration>());
      final banEntry = (banned! as EmbedModeration).entry;
      expect(banEntry.action, ModAction.banned);
      expect(banEntry.target, 'alice');
      expect(banEntry.moderator, 'mod1');
      expect(banEntry.duration, isNull);
      expect(banEntry.text, isNull);

      // unbanned
      final unbanned = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'entry': {
          'action': 'unbanned',
          'target': 'alice',
          'moderator': 'mod1',
          'duration': '10 minutes',
          'text': 'bad text',
        },
      }, at);
      expect(unbanned, isA<EmbedModeration>());
      final unbanEntry = (unbanned! as EmbedModeration).entry;
      expect(unbanEntry.action, ModAction.unbanned);
      expect(unbanEntry.target, 'alice');
      expect(unbanEntry.moderator, 'mod1');
      expect(unbanEntry.duration, isNull);
      expect(unbanEntry.text, isNull);

      // timeoutLifted
      final timeoutLifted = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'entry': {
          'action': 'timeoutLifted',
          'target': 'alice',
          'moderator': 'mod1',
          'duration': '10 minutes',
          'text': 'bad text',
        },
      }, at);
      expect(timeoutLifted, isA<EmbedModeration>());
      final tlEntry = (timeoutLifted! as EmbedModeration).entry;
      expect(tlEntry.action, ModAction.timeoutLifted);
      expect(tlEntry.target, 'alice');
      expect(tlEntry.moderator, 'mod1');
      expect(tlEntry.duration, isNull);
      expect(tlEntry.text, isNull);
    });

    test('v: 1.0 accepted', () {
      final msg = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'ready',
        'v': 1.0,
      }, at);
      expect(msg, isA<EmbedReady>());
    });

    test('v: 2 rejected', () {
      final msg = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'ready',
        'v': 2,
      }, at);
      expect(msg, isNull);
    });

    test('missing source / wrong source rejected', () {
      expect(parseEmbedMessage({'type': 'ready', 'v': 1}, at), isNull);
      expect(
        parseEmbedMessage({'source': 'other', 'type': 'ready', 'v': 1}, at),
        isNull,
      );
    });

    test('non-map rejected', () {
      expect(parseEmbedMessage(null, at), isNull);
      expect(parseEmbedMessage('not a map', at), isNull);
      expect(parseEmbedMessage(123, at), isNull);
      expect(parseEmbedMessage([1, 2, 3], at), isNull);
    });

    test('unknown action rejected', () {
      expect(
        parseEmbedMessage({
          'source': 'betterchat',
          'type': 'moderation',
          'v': 1,
          'entry': {'action': 'unknownAction', 'target': 'alice'},
        }, at),
        isNull,
      );
    });

    test('unknown type rejected', () {
      expect(
        parseEmbedMessage({
          'source': 'betterchat',
          'type': 'somethingElse',
          'v': 1,
        }, at),
        isNull,
      );
    });

    test('non-string target rejected', () {
      expect(
        parseEmbedMessage({
          'source': 'betterchat',
          'type': 'moderation',
          'v': 1,
          'entry': {'action': 'banned', 'target': 12345},
        }, at),
        isNull,
      );
    });

    test('target over 64 chars rejected', () {
      expect(
        parseEmbedMessage({
          'source': 'betterchat',
          'type': 'moderation',
          'v': 1,
          'entry': {'action': 'banned', 'target': 'a' * 65},
        }, at),
        isNull,
      );
    });

    test('missing target on banned rejected', () {
      expect(
        parseEmbedMessage({
          'source': 'betterchat',
          'type': 'moderation',
          'v': 1,
          'entry': {'action': 'banned'},
        }, at),
        isNull,
      );
      expect(
        parseEmbedMessage({
          'source': 'betterchat',
          'type': 'moderation',
          'v': 1,
          'entry': {'action': 'banned', 'target': null},
        }, at),
        isNull,
      );
      expect(
        parseEmbedMessage({
          'source': 'betterchat',
          'type': 'moderation',
          'v': 1,
          'entry': {'action': 'banned', 'target': '   '},
        }, at),
        isNull,
      );
    });

    test("text over 500 truncated to 500 + '…'", () {
      final msg = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'entry': {'action': 'deleted', 'target': 'alice', 'text': 'x' * 505},
      }, at);
      expect(msg, isA<EmbedModeration>());
      final entry = (msg! as EmbedModeration).entry;
      expect(entry.text, '${'x' * 500}…');
    });

    test('empty-string moderator becomes null', () {
      final msg = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'entry': {'action': 'banned', 'target': 'alice', 'moderator': '   '},
      }, at);
      expect(msg, isA<EmbedModeration>());
      final entry = (msg! as EmbedModeration).entry;
      expect(entry.moderator, isNull);
    });

    test('extra unknown fields ignored', () {
      final ready = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'ready',
        'v': 1,
        'extra': 'ignored',
      }, at);
      expect(ready, isA<EmbedReady>());

      final mod = parseEmbedMessage({
        'source': 'betterchat',
        'type': 'moderation',
        'v': 1,
        'foo': 'bar',
        'entry': {
          'action': 'banned',
          'target': 'alice',
          'extraEntryField': 123,
        },
      }, at);
      expect(mod, isA<EmbedModeration>());
      final entry = (mod! as EmbedModeration).entry;
      expect(entry.action, ModAction.banned);
      expect(entry.target, 'alice');
    });
  });

  group('WebModLogController', () {
    test('receive ready → ready true', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final initial = container.read(webModLogProvider('frame-1'));
      expect(initial.ready, isFalse);
      expect(initial.entries, isEmpty);

      container
          .read(webModLogProvider('frame-1').notifier)
          .receive(const EmbedReady());

      final updated = container.read(webModLogProvider('frame-1'));
      expect(updated.ready, isTrue);
      expect(updated.entries, isEmpty);
    });

    test('moderation entries newest first', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final now = DateTime(2026, 12, 1, 12, 0);
      final entry1 = ModLogEntry(
        at: now,
        action: ModAction.banned,
        target: 'alice',
      );
      final entry2 = ModLogEntry(
        at: now,
        action: ModAction.unbanned,
        target: 'bob',
      );

      final controller = container.read(webModLogProvider('frame-2').notifier);
      controller.receive(EmbedModeration(entry1));
      controller.receive(EmbedModeration(entry2));

      final state = container.read(webModLogProvider('frame-2'));
      expect(state.ready, isTrue);
      expect(state.entries, [entry2, entry1]);
    });

    test(
      'cap at KickChatState.modLogLimit (add 205, expect 200 and newest first)',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final now = DateTime(2026, 12, 1, 12, 0);
        final controller = container.read(
          webModLogProvider('frame-3').notifier,
        );

        for (var i = 1; i <= 205; i++) {
          controller.receive(
            EmbedModeration(
              ModLogEntry(at: now, action: ModAction.banned, target: 'user-$i'),
            ),
          );
        }

        final state = container.read(webModLogProvider('frame-3'));
        expect(state.entries.length, KickChatState.modLogLimit);
        expect(KickChatState.modLogLimit, 200);
        expect(state.entries.first.target, 'user-205');
        expect(state.entries.last.target, 'user-6');
      },
    );
  });
}
