import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_chat.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_reducer.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_state.dart';

/// The reducer against BetterChat's own golden scenarios.
///
/// Each `<name>.expected.json` (vendored into test/fixtures/betterchat/ by
/// tool/sync_betterchat.sh) is the exact op stream BetterChat's core emitted
/// for a scripted session, interleaved with the host calls that caused it.
/// It is folded through [reduceChatOps] and, alongside, through a naive
/// mirror written straight from docs/core-protocol.md over the raw JSON; the
/// two must agree on every row after every batch. Where a scenario logs the
/// whole session, the mirror's length must also equal each trim's `keep` —
/// the core's own count of what the host holds.

const _dir = 'test/fixtures/betterchat/scenarios';

typedef Json = Map<String, Object?>;

Object? _readJson(String path) => jsonDecode(File(path).readAsStringSync());

/// The protocol, applied to plain JSON with no cleverness at all.
final class _Mirror {
  final rows = <Json>[];
  final verified = <String>{};
  Object? pin = 'none yet';

  void apply(Json op) {
    switch (op['op']) {
      case 'append':
        rows.add(jsonDecode(jsonEncode(op['row'])) as Json);
      case 'update':
        final row = rows.where((r) => r['id'] == op['id']).firstOrNull;
        row?.addAll(op['patch']! as Json);
      case 'remove':
        rows.removeWhere((r) => r['id'] == op['id']);
      case 'trim':
        final ids = (op['ids']! as List).toSet();
        rows.removeWhere((r) => ids.contains(r['id']));
      case 'clear':
        rows.clear();
      case 'verify':
        verified.add(op['key']! as String);
      case 'pin':
        pin = op['pin'];
    }
  }
}

void _expectSameRows(KickChatState state, _Mirror mirror, String where) {
  expect(
    state.rows.map((r) => r.id).toList(),
    mirror.rows.map((r) => r['id']).toList(),
    reason: '$where: row ids',
  );
  for (final (i, row) in state.rows.indexed) {
    final json = mirror.rows[i];
    switch (row) {
      case ChatMessage():
        expect(json['kind'], 'message', reason: where);
        expect(row.repeats, json['repeats'], reason: '$where: repeats');
        expect(row.deleted, json['deleted'], reason: '$where: deleted');
        expect(row.color, json['color'], reason: '$where: color');
        expect(row.mentionsMe, json['mentionsMe'], reason: '$where: mention');
        expect(
          [for (final b in row.badges) (b.key, b.kind, b.hidden)],
          [
            for (final b in (json['badges']! as List).cast<Json>())
              (b['key'], b['kind'], b['hidden']),
          ],
          reason: '$where: badges',
        );
        for (final (j, part) in row.parts.indexed) {
          final raw = (json['parts']! as List)[j] as Json;
          expect(part, _partOf(raw['t']), reason: '$where: part $j type');
          if (part is ChatMentionPart) {
            expect(
              state.isVerified(part),
              raw['verified'] == true || mirror.verified.contains(raw['key']),
              reason: '$where: @${part.name} verified',
            );
          }
          if (part is ChatEmotePart) {
            expect(part.count, raw['count'], reason: '$where: emote count');
          }
        }
      case ChatLine():
        expect(json['kind'], 'line', reason: where);
        expect(row.style.name, json['style'], reason: where);
        expect(row.segs, hasLength((json['segs']! as List).length));
      case ChatCard():
        expect(json['kind'], 'card', reason: where);
        expect(row.card, json['card'], reason: where);
        expect(row.detail, hasLength((json['detail']! as List).length));
    }
  }
}

Matcher _partOf(Object? t) => switch (t) {
  'text' => isA<ChatTextPart>(),
  'emote' => isA<ChatEmotePart>(),
  'mention' => isA<ChatMentionPart>(),
  _ => isA<Never>(),
};

/// Folds a scenario's log through the reducer and the mirror, checking them
/// against each other as it goes. Host calls that change host-side state are
/// played the way the controller plays them.
KickChatState _run(
  String name, {
  void Function(Json entry, KickChatState state)? after,
}) {
  final scenario = _readJson('$_dir/$name.json')! as Json;
  final log = (_readJson('$_dir/$name.expected.json')! as List).cast<Json>();
  final wholeSession = scenario['logJoin'] == true;
  var state = const KickChatState();
  final mirror = _Mirror();

  for (final (i, entry) in log.indexed) {
    final where = '$name, entry $i';
    if (entry['call'] case final String call) {
      final args = (entry['args'] as List?) ?? const [];
      switch (call) {
        case 'setHeld':
          state = holdChat(state, args.first! as bool);
        case 'watchUser':
          state = state.copyWith(
            userCard: args.first == null
                ? null
                : OpenUserCard(username: args.first! as String, loading: false),
          );
        case 'dropRows':
          // The overlay's fade: the host took these away by itself.
          for (final id in args.first! as List) {
            state = reduceChatOps(state, [
              {'op': 'remove', 'id': id},
            ]);
            mirror.rows.removeWhere((r) => r['id'] == id);
          }
      }
    }
    if (entry['ops'] case final List<Object?> ops) {
      state = reduceChatOps(state, ops);
      for (final op in ops.cast<Json>()) {
        mirror.apply(op);
        if (op['op'] == 'trim') {
          final keep = op['keep']! as int;
          if (wholeSession) {
            expect(mirror.rows, hasLength(keep), reason: '$where: keep');
          } else {
            // Rows from before the log started are the core's, not ours.
            expect(mirror.rows.length, lessThanOrEqualTo(keep), reason: where);
          }
        }
      }
      _expectSameRows(state, mirror, where);
      if (mirror.pin != 'none yet') {
        expect(
          state.pin?.msgId,
          (mirror.pin as Json?)?['msgId'],
          reason: where,
        );
      }
    }
    after?.call(entry, state);
  }
  return state;
}

void main() {
  final names =
      Directory(_dir)
          .listSync()
          .map((f) => f.uri.pathSegments.last)
          .where((f) => f.endsWith('.expected.json'))
          .map((f) => f.replaceFirst('.expected.json', ''))
          .toList()
        ..sort();

  test('every BetterChat scenario is vendored', () {
    expect(names, hasLength(greaterThanOrEqualTo(24)));
  });

  group('golden scenario', () {
    for (final name in names) {
      test(name, () => _run(name));
    }
  });

  test('every op in every scenario parses', () {
    for (final name in names) {
      final log = (_readJson('$_dir/$name.expected.json')! as List)
          .cast<Json>();
      for (final ops in log.map((e) => e['ops']).whereType<List<Object?>>()) {
        for (final op in ops.cast<Json>()) {
          if (op['op'] == 'append') {
            expect(
              ChatRow.fromJson(op['row']),
              isNotNull,
              reason: '$name: $op',
            );
          }
          if (op['op'] case 'pin' when op['pin'] != null) {
            expect(ChatPin.fromJson(op['pin']), isNotNull);
          }
          if (op['op'] == 'status') {
            expect(ChatStatus.fromJson(op['status']), isNotNull);
          }
        }
      }
    }
  });

  test('join: lines, the backfill and the pin, then connected', () {
    final state = _run('join');
    expect(state.channelInfo?.slug, 'xqc');
    expect(state.pin?.username, 'ModMike');
    expect(state.pin?.parts.whereType<ChatEmotePart>().single.name, 'KEKW');
    expect(state.status?.state, ChatConnection.offline);
    expect(state.rows.whereType<ChatMessage>().map((m) => m.msgId), [
      'h-1',
      'h-2',
      'h-3',
    ]);
  });

  test('history-trim: rows that arrive while held wait out of view', () {
    var sawHeld = false;
    final state = _run(
      'history-trim',
      after: (entry, state) {
        if (state.held && state.heldBack > 0) {
          sawHeld = true;
          expect(state.visibleCount, state.rows.length - state.heldBack);
          expect(
            state.unseen,
            state.heldBack,
            reason: 'all three are messages',
          );
        }
      },
    );
    expect(sawHeld, isTrue);
    expect(state.held, isFalse);
    expect(state.heldBack, 0);
    expect(state.visibleCount, state.rows.length);
  });

  test('deleted: greyed with its reason, or gone', () {
    final messages = _run('deleted').rows.whereType<ChatMessage>().toList();
    expect(messages.where((m) => m.deleted == 'deleted'), hasLength(1));
    expect(messages, hasLength(2), reason: 'one removed under "remove"');
  });

  test('repeat: copies are counted onto the row', () {
    final messages = _run('repeat').rows.whereType<ChatMessage>();
    expect(messages.map((m) => m.repeats), contains(greaterThan(1)));
  });

  test('events: every card kind, counts left for the host', () {
    final cards = _run('events').rows.whereType<ChatCard>().toList();
    expect(cards.map((c) => c.card).toSet(), {
      'sub',
      'gift',
      'kicks',
      'reward',
      'host',
    });
    final host = cards.lastWhere((c) => c.card == 'host');
    expect(
      host.detail.first,
      isA<ChatCountSeg>()
          .having((s) => s.n, 'n', 1204)
          .having((s) => s.units, 'units', 'viewers'),
    );
  });

  test('pin: an expiring pin ends as no pin', () {
    expect(_run('pin').pin, isNull);
  });

  test('user-card: a watched user\'s messages land in the open card', () {
    final state = _run(
      'user-card',
      after: (entry, state) {
        if (entry['ops'] case final List<Object?> ops
            when ops.cast<Json>().any((op) => op['op'] == 'history')) {
          final op = ops.cast<Json>().firstWhere((op) => op['op'] == 'history');
          expect(state.userCard?.count, op['count']);
          expect(
            state.userCard?.history.first.text,
            (op['entry']! as Json)['text'],
          );
        }
      },
    );
    expect(state.userCard, isNull, reason: 'watchUser(null) closed it');
  });

  test('a pin starts folded when collapsePinned says so, every time', () {
    var state = const KickChatState(
      settings: ChatViewSettings(collapsePinned: true),
    );
    const pin = {
      'op': 'pin',
      'pin': {'msgId': 'p', 'username': 'a', 'color': '#fff', 'parts': []},
    };
    state = reduceChatOps(state, [pin]);
    expect(state.pinCollapsed, isTrue);
    state = state.copyWith(pinCollapsed: false);
    state = reduceChatOps(state, [pin]);
    expect(state.pinCollapsed, isTrue);
  });

  test('unknown ops, rows and patch keys are ignored', () {
    var state = reduceChatOps(const KickChatState(), [
      {'op': 'teleport'},
      {
        'op': 'append',
        'row': {'kind': 'hologram', 'id': 'r1'},
      },
      {
        'op': 'append',
        'row': {
          'kind': 'message',
          'id': 'r2',
          'msgId': 'm',
          'username': 'Ann',
          'color': '#abc',
          'parts': [
            {'t': 'text', 'text': 'hi'},
            {'t': 'sparkle'},
          ],
        },
      },
    ]);
    state = reduceChatOps(state, [
      {
        'op': 'update',
        'id': 'r2',
        'patch': {'glow': true, 'repeats': 2},
      },
      {
        'op': 'update',
        'id': 'nope',
        'patch': {'repeats': 9},
      },
      {'op': 'remove', 'id': 'nope'},
    ]);
    final row = state.rows.single as ChatMessage;
    expect(row.repeats, 2);
    expect(row.parts, hasLength(1));
  });

  group('moderation log', () {
    test('a ban line with " by " moderator', () {
      final now = DateTime.utc(2026, 12, 1, 12, 0);
      final state = reduceChatOps(
        const KickChatState(),
        [
          {
            'op': 'append',
            'row': {
              'kind': 'line',
              'id': 'l1',
              'style': 'mod',
              'icon': '🔨',
              'segs': [
                {'t': 'user', 'name': 'Ann'},
                {'t': 'text', 'text': ' was banned'},
                {'t': 'text', 'text': ' by '},
                {'t': 'user', 'name': 'ModMike'},
              ],
            },
          },
        ],
        now: now,
      );
      expect(state.modLog, hasLength(1));
      final entry = state.modLog.first;
      expect(entry.action, ModAction.banned);
      expect(entry.target, 'Ann');
      expect(entry.moderator, 'ModMike');
      expect(entry.duration, isNull);
      expect(entry.text, isNull);
      expect(entry.at, now);
    });

    test('timeout line without moderator', () {
      final now = DateTime.utc(2026, 12, 1, 12, 0);
      final state = reduceChatOps(
        const KickChatState(),
        [
          {
            'op': 'append',
            'row': {
              'kind': 'line',
              'id': 'l2',
              'style': 'mod',
              'icon': '⏳',
              'segs': [
                {'t': 'user', 'name': 'Ann'},
                {'t': 'text', 'text': ' was timed out for 10 minutes'},
              ],
            },
          },
        ],
        now: now,
      );
      expect(state.modLog, hasLength(1));
      final entry = state.modLog.first;
      expect(entry.action, ModAction.timedOut);
      expect(entry.target, 'Ann');
      expect(entry.duration, '10 minutes');
      expect(entry.moderator, isNull);
      expect(entry.at, now);
    });

    test("'s timeout was lifted", () {
      final now = DateTime.utc(2026, 12, 1, 12, 0);
      final state = reduceChatOps(
        const KickChatState(),
        [
          {
            'op': 'append',
            'row': {
              'kind': 'line',
              'id': 'l3',
              'style': 'mod',
              'icon': '🔓',
              'segs': [
                {'t': 'user', 'name': 'Ann'},
                {'t': 'text', 'text': "'s timeout was lifted"},
                {'t': 'text', 'text': ' by '},
                {'t': 'user', 'name': 'ModMike'},
              ],
            },
          },
        ],
        now: now,
      );
      expect(state.modLog, hasLength(1));
      final entry = state.modLog.first;
      expect(entry.action, ModAction.timeoutLifted);
      expect(entry.target, 'Ann');
      expect(entry.moderator, 'ModMike');
      expect(entry.at, now);
    });

    test('chat cleared line', () {
      final now = DateTime.utc(2026, 12, 1, 12, 0);
      final state = reduceChatOps(
        const KickChatState(),
        [
          {
            'op': 'append',
            'row': {
              'kind': 'line',
              'id': 'l4',
              'style': 'mod',
              'icon': '🧹',
              'segs': [
                {'t': 'text', 'text': 'Chat was cleared by a moderator'},
              ],
            },
          },
        ],
        now: now,
      );
      expect(state.modLog, hasLength(1));
      final entry = state.modLog.first;
      expect(entry.action, ModAction.chatCleared);
      expect(entry.target, isNull);
      expect(entry.moderator, isNull);
      expect(entry.at, now);
    });

    test('message deleted update records once, ignores duplicate or banned', () {
      final now = DateTime.utc(2026, 12, 1, 12, 0);
      var state = reduceChatOps(
        const KickChatState(),
        [
          {
            'op': 'append',
            'row': {
              'kind': 'message',
              'id': 'r1',
              'msgId': 'm1',
              'username': 'bob',
              'color': '#fff',
              'parts': [
                {'t': 'text', 'text': 'spam '},
                {
                  't': 'emote',
                  'id': 'e1',
                  'name': 'LUL',
                  'url': 'https://...',
                  'count': 2,
                },
              ],
            },
          },
        ],
        now: now,
      );
      expect(state.modLog, isEmpty);

      state = reduceChatOps(
        state,
        [
          {
            'op': 'update',
            'id': 'r1',
            'patch': {'deleted': 'deleted'},
          },
        ],
        now: now,
      );
      expect(state.modLog, hasLength(1));
      final entry = state.modLog.first;
      expect(entry.action, ModAction.deleted);
      expect(entry.target, 'bob');
      expect(entry.text, 'spam LUL ×2');
      expect(entry.at, now);

      // Second identical update adds nothing
      state = reduceChatOps(
        state,
        [
          {
            'op': 'update',
            'id': 'r1',
            'patch': {'deleted': 'deleted'},
          },
        ],
        now: now,
      );
      expect(state.modLog, hasLength(1));

      // Update with 'banned' adds nothing
      state = reduceChatOps(
        state,
        [
          {
            'op': 'append',
            'row': {
              'kind': 'message',
              'id': 'r2',
              'msgId': 'm2',
              'username': 'alice',
              'color': '#fff',
              'parts': [
                {'t': 'text', 'text': 'hi'},
              ],
            },
          },
          {
            'op': 'update',
            'id': 'r2',
            'patch': {'deleted': 'banned'},
          },
        ],
        now: now,
      );
      expect(state.modLog, hasLength(1));
    });

    test('clear op keeps the log', () {
      var state = reduceChatOps(
        const KickChatState(),
        [
          {
            'op': 'append',
            'row': {
              'kind': 'line',
              'id': 'l1',
              'style': 'mod',
              'icon': '🔨',
              'segs': [
                {'t': 'user', 'name': 'bob'},
                {'t': 'text', 'text': ' was banned'},
              ],
            },
          },
        ],
      );
      expect(state.modLog, hasLength(1));
      expect(state.rows, hasLength(1));

      state = reduceChatOps(state, [
        {'op': 'clear'},
      ]);
      expect(state.rows, isEmpty);
      expect(state.modLog, hasLength(1));
    });

    test('cap: 205 ban lines -> 200 entries, newest first', () {
      final ops = [
        for (var i = 0; i < 205; i++)
          {
            'op': 'append',
            'row': {
              'kind': 'line',
              'id': 'l$i',
              'style': 'mod',
              'icon': '🔨',
              'segs': [
                {'t': 'user', 'name': 'user_$i'},
                {'t': 'text', 'text': ' was banned'},
              ],
            },
          },
      ];
      final state = reduceChatOps(const KickChatState(), ops);
      expect(state.modLog, hasLength(KickChatState.modLogLimit));
      expect(state.modLog.first.target, 'user_204');
      expect(state.modLog.last.target, 'user_5');
    });

    test(
      'folding ban-timeout-unban scenario yields banned, timedOut, and unbanned/timeoutLifted',
      () {
        final log = (_readJson('$_dir/ban-timeout-unban.expected.json')! as List)
            .cast<Json>();
        var state = const KickChatState();
        for (final entry in log) {
          if (entry['ops'] case final List<Object?> ops) {
            state = reduceChatOps(state, ops);
          }
        }
        expect(state.modLog.any((e) => e.action == ModAction.banned), isTrue);
        expect(state.modLog.any((e) => e.action == ModAction.timedOut), isTrue);
        expect(
          state.modLog.any(
            (e) =>
                e.action == ModAction.unbanned ||
                e.action == ModAction.timeoutLifted,
          ),
          isTrue,
        );
      },
    );
  });
}
