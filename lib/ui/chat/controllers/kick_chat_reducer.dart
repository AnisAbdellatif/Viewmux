/// How BetterChat's operations become a [KickChatState].
///
/// Pure functions, no engine and no Flutter, so the golden op streams from
/// BetterChat's own tests can drive them directly
/// (`test/kick_chat_reducer_test.dart`). What each op means is
/// `docs/core-protocol.md`, "Operations"; the web page's `applyOp` in
/// `site/app.js` is the reference for drawing them, and this follows it.
/// The moderation log is folded here too, from `mod` lines and
/// `deleted: 'deleted'` updates.
library;

import '../../../domain/models/kick_chat.dart';
import 'kick_chat_state.dart';

typedef _Json = Map<String, Object?>;

/// Applies one batch from the core's `onOps`, in order.
///
/// Ops it does not know are skipped, as the protocol asks; so are updates
/// and removals for rows it does not have.
KickChatState reduceChatOps(
  KickChatState state,
  List<Object?> ops, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  List<ModLogEntry>? added;

  // One copy of the list per batch, however many ops touch it.
  List<ChatRow>? rows;
  List<ChatRow> mutableRows() => rows ??= [...state.rows];
  var next = state;
  var heldBack = state.heldBack;
  var unseen = state.unseen;
  Set<String>? verified;

  for (final op in ops) {
    if (op is! _Json) continue;
    switch (op['op']) {
      case 'append':
        final row = ChatRow.fromJson(op['row']);
        if (row == null) break;
        mutableRows().add(row);
        if (state.held) {
          heldBack++;
          if (row is ChatMessage) unseen++;
        }
        if (row is ChatLine) {
          if (ModLogEntry.fromLine(row, at) case final e?) {
            (added ??= []).add(e);
          }
        }
      case 'update':
        final list = mutableRows();
        final idx = _indexOf(list, op['id']);
        if (idx == -1) break;
        if ((list[idx], op['patch']) case (
          final ChatMessage message,
          final _Json patch,
        )) {
          if (patch['deleted'] == 'deleted' && message.deleted != 'deleted') {
            (added ??= []).add(
              ModLogEntry(
                at: at,
                action: ModAction.deleted,
                target: message.username,
                text: chatPlainText(message.parts),
              ),
            );
          }
          list[idx] = message.patched(patch);
        }
      case 'remove':
        final list = mutableRows();
        final idx = _indexOf(list, op['id']);
        if (idx == -1) break;
        if (idx >= list.length - heldBack) heldBack--;
        list.removeAt(idx);
      case 'trim':
        // Always the oldest rows, oldest first.
        if (op['ids'] case final List<Object?> ids when ids.isNotEmpty) {
          final gone = ids.toSet();
          mutableRows().removeWhere((row) => gone.contains(row.id));
        }
      case 'clear':
        mutableRows().clear();
        heldBack = 0;
        unseen = 0;
      case 'verify':
        if (op['key'] case final String key) {
          (verified ??= {...state.verified}).add(key);
        }
      case 'pin':
        // Every pin is a new one as far as the viewer is concerned, so it
        // opens or starts folded as the setting says, whatever became of the
        // last.
        next = next.copyWith(
          pin: ChatPin.fromJson(op['pin']),
          pinCollapsed: next.settings.collapsePinned,
        );
      case 'status':
        next = next.copyWith(status: ChatStatus.fromJson(op['status']));
      case 'channel':
        next = next.copyWith(channelInfo: ChatChannel.fromJson(op['channel']));
      case 'history':
        final card = next.userCard;
        if (card == null || op['user'] != card.key) break;
        final entry = ChatHistoryEntry.fromJson(op['entry']);
        if (entry == null) break;
        next = next.copyWith(
          userCard: card.copyWith(
            history: [
              entry,
              ...card.history.take(OpenUserCard.historyLimit - 1),
            ],
            count: switch (op['count']) {
              final num count => count.toInt(),
              _ => card.count + 1,
            },
          ),
        );
    }
  }

  final list = rows;
  return next.copyWith(
    rows: list == null ? null : List.unmodifiable(list),
    heldBack: heldBack.clamp(0, (list ?? state.rows).length),
    unseen: unseen,
    verified: verified == null ? null : Set.unmodifiable(verified),
    modLog: added == null
        ? null
        : List.unmodifiable(
            [
              ...added.reversed,
              ...state.modLog,
            ].take(KickChatState.modLogLimit),
          ),
  );
}

/// The viewer scrolled up to read ([held]), or came back to the bottom.
/// Letting go brings in whatever was held back.
KickChatState holdChat(KickChatState state, bool held) {
  if (held == state.held) return state;
  return state.copyWith(held: held, heldBack: 0, unseen: 0);
}

/// Searched from the newest end: repeats and deletions are nearly always
/// about recent rows.
int _indexOf(List<ChatRow> rows, Object? id) {
  for (var i = rows.length - 1; i >= 0; i--) {
    if (rows[i].id == id) return i;
  }
  return -1;
}
