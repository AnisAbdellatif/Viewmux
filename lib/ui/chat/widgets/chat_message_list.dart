import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/kick_chat.dart';
import '../controllers/kick_chat_controller.dart';
import 'chat_look.dart';
import 'chat_pills.dart';
import 'chat_rows.dart';

/// The chat's rows, newest at the bottom, with the hold and status pills
/// over them.
///
/// A reversed lazy list: offset zero is the newest message, so following the
/// chat costs nothing — new rows land at the bottom and the view stays
/// there — and the core's trims come off the far end, out of sight. Only the
/// rows on screen are built, and the core's trim bounds how many exist.
///
/// Scrolling up holds the chat. The controller tells the core (which then
/// keeps twice the history) and keeps new rows out of the list until the
/// viewer comes back down, so what they are reading stands still instead of
/// being pushed up by every message below it. The pill counts what is
/// waiting and jumps back to it.
class ChatMessageList extends ConsumerStatefulWidget {
  const ChatMessageList({required this.tabId, this.onUserTap, super.key});

  final int tabId;
  final ChatUserTap? onUserTap;

  @override
  ConsumerState<ChatMessageList> createState() => _ChatMessageListState();
}

class _ChatMessageListState extends ConsumerState<ChatMessageList> {
  final _scroll = ScrollController();
  double _lastOffset = 0;

  /// Moving back down, this close to the newest message counts as there —
  /// the web page's allowance, so a wheel notch short does not leave the chat
  /// held.
  static const _nearBottom = 40.0;

  List<ChatRow>? _indexed;
  var _indexOf = <String, int>{};

  KickChatController get _chat =>
      ref.read(kickChatProvider(widget.tabId).notifier);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final offset = _scroll.offset;
    final movedUp = offset > _lastOffset;
    _lastOffset = offset;
    final state = ref.read(kickChatProvider(widget.tabId));
    if (!state.settings.scrollback) return;
    if (offset <= 1 || (!movedUp && offset < _nearBottom)) {
      if (state.held) {
        _chat.setHeld(false);
        _settleAtBottom();
      }
    } else if (movedUp && !state.held) {
      _chat.setHeld(true);
    }
  }

  void _jumpToLatest() {
    _chat.jumpToLatest();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Rows held back come in at the bottom; land on them once laid out.
  void _settleAtBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (ref.read(kickChatProvider(widget.tabId)).held) return;
      if (_scroll.offset != 0) _scroll.jumpTo(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(
      kickChatProvider(widget.tabId).select(
        (s) => (
          rows: s.rows,
          visible: s.visibleCount,
          held: s.held,
          unseen: s.unseen,
          verified: s.verified,
          settings: s.settings,
          status: s.status,
        ),
      ),
    );
    // Following, but a few pixels short of the bottom: new rows would land
    // under the edge.
    ref.listen(kickChatProvider(widget.tabId).select((s) => s.rows.length), (
      _,
      _,
    ) {
      if (_scroll.hasClients && _scroll.offset != 0) _settleAtBottom();
    });

    final rows = chat.rows;
    final visible = chat.visible;
    if (!identical(rows, _indexed)) {
      _indexed = rows;
      _indexOf = {for (final (i, row) in rows.indexed) row.id: i};
    }
    final look = ChatLook(
      settings: chat.settings,
      isVerified: (part) => part.verified || chat.verified.contains(part.key),
      onUserTap: chat.settings.userCards ? widget.onUserTap : null,
    );
    final status = chat.status;

    return Stack(
      children: [
        Positioned.fill(
          // Selectable, so a viewer can copy a message or a name. Held rows
          // wait out of view (see reduceChatOps), so a selection is not
          // shifted by new arrivals while the viewer reads back.
          child: SelectionArea(
            child: ListView.builder(
              controller: _scroll,
              reverse: true,
              physics: chat.settings.scrollback
                  ? null
                  : const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
              itemCount: visible,
              // Rows keep their elements as new ones push them along, so an
              // animated emote does not restart with every message.
              findChildIndexCallback: (key) {
                final at = _indexOf[(key as ValueKey<String>).value];
                if (at == null || at >= visible) return null;
                return visible - 1 - at;
              },
              itemBuilder: (context, index) {
                final row = rows[visible - 1 - index];
                return Padding(
                  key: ValueKey(row.id),
                  padding: EdgeInsets.only(top: chat.settings.messageGap),
                  child: ChatRowView(row, look: look),
                );
              },
            ),
          ),
        ),
        Positioned(
          left: 8,
          right: 8,
          bottom: 10,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (chat.held && chat.settings.scrollback)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ChatHoldPill(
                    unseen: chat.unseen,
                    onPressed: _jumpToLatest,
                  ),
                ),
              if (ChatStatusPill.shows(status)) ChatStatusPill(status!),
            ],
          ),
        ),
      ],
    );
  }
}
