/// How BetterChat's operations become a [KickChatState].
///
/// Pure functions, no engine and no Flutter, so the golden op streams from
/// BetterChat's own tests can drive them directly
/// (`test/kick_chat_reducer_test.dart`). What each op means is
/// `docs/core-protocol.md`, "Operations"; the web page's `applyOp` in
/// `site/app.js` is the reference for drawing them, and this follows it.
library;

import '../../../domain/models/kick_chat.dart';
import 'kick_chat_state.dart';

typedef _Json = Map<String, Object?>;

/// Applies one batch from the core's `onOps`, in order.
///
/// Ops it does not know are skipped, as the protocol asks; so are updates
/// and removals for rows it does not have.
KickChatState reduceChatOps(KickChatState state, List<Object?> ops) {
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
      case 'update':
        final list = mutableRows();
        final at = _indexOf(list, op['id']);
        if (at == -1) break;
        if ((list[at], op['patch']) case (
          final ChatMessage message,
          final _Json patch,
        )) {
          list[at] = message.patched(patch);
        }
      case 'remove':
        final list = mutableRows();
        final at = _indexOf(list, op['id']);
        if (at == -1) break;
        if (at >= list.length - heldBack) heldBack--;
        list.removeAt(at);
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
