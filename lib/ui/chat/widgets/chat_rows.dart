import 'package:material_ui/material_ui.dart';

import '../../../domain/models/kick_chat.dart';
import 'chat_inline.dart';
import 'chat_look.dart';

/// One row of the chat list, whichever kind the core sent.
class ChatRowView extends StatelessWidget {
  const ChatRowView(this.row, {required this.look, super.key});

  final ChatRow row;
  final ChatLook look;

  @override
  Widget build(BuildContext context) => switch (row) {
    final ChatMessage message => ChatMessageRow(message, look: look),
    final ChatLine line => ChatLineRow(line, look: look),
    final ChatCard card => ChatCardRow(card, look: look),
  };
}

/// A chat message: an optional reply line, then timestamp, repeat count,
/// badges, the coloured name and the content, as one wrapping paragraph.
class ChatMessageRow extends StatelessWidget {
  const ChatMessageRow(this.message, {required this.look, super.key});

  final ChatMessage message;
  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    final m = message;
    final deleted = m.deleted != null;
    final time = look.settings.timestamps ? look.time(m.createdAt) : '';
    final content = deleted
        ? const TextStyle(decoration: TextDecoration.lineThrough)
        : null;

    Widget row = Text.rich(
      TextSpan(
        style: look.base,
        children: [
          if (time.isNotEmpty)
            TextSpan(
              text: '$time ',
              style: const TextStyle(
                color: ChatColors.timestamp,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          if (m.repeats > 1)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: _RepeatCount(m.repeats, look: look),
            ),
          ...badgeSpans(m.badges, look),
          userSpan(
            m.username,
            look,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: ChatColors.parse(m.color),
            ),
          ),
          const TextSpan(text: ': '),
          ...partSpans(m.parts, look, style: content),
          if (m.deleted case final reason?)
            TextSpan(
              text: ' ($reason)',
              style: const TextStyle(
                color: ChatColors.muted,
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
    );
    if (m.reply case final reply?) {
      row = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ReplyLine(reply, look: look),
          row,
        ],
      );
    }
    if (deleted) row = Opacity(opacity: 0.4, child: row);

    return Container(
      decoration: m.mentionsMe
          ? BoxDecoration(
              color: ChatColors.kickGreen.withValues(alpha: 0.12),
              // No radius: Flutter draws one only on a uniform border.
              border: const Border(
                left: BorderSide(color: ChatColors.kickGreen, width: 3),
              ),
            )
          : null,
      padding: EdgeInsets.fromLTRB(m.mentionsMe ? 6 : 4, 2, 4, 2),
      child: row,
    );
  }
}

/// "×3": copies of this message folded onto the row.
class _RepeatCount extends StatelessWidget {
  const _RepeatCount(this.count, {required this.look});

  final int count;
  final ChatLook look;

  @override
  Widget build(BuildContext context) => Tooltip(
    // "copies", not "posted N times": with an allowance above one, earlier
    // copies got rows of their own and this counts the ones folded in.
    message: '$count copies',
    child: Container(
      margin: EdgeInsets.only(right: look.fontSize * 0.4),
      padding: EdgeInsets.symmetric(horizontal: look.fontSize * 0.35),
      decoration: BoxDecoration(
        color: ChatColors.kickGreen.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '×$count',
        style: look.base.copyWith(
          color: ChatColors.kickGreen,
          fontWeight: FontWeight.w700,
          fontSize: look.fontSize * 0.85,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

/// "↩ Replying to @ann: …" on one line, the whole of it in a tooltip.
class _ReplyLine extends StatelessWidget {
  const _ReplyLine(this.reply, {required this.look});

  final ChatReply reply;
  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    final style = look.base.copyWith(
      fontSize: look.fontSize * 0.88,
      color: ChatColors.muted,
    );
    final name = reply.username;
    return Tooltip(
      message: '@${name ?? '?'}: ${partsText(reply.parts)}',
      waitDuration: const Duration(milliseconds: 400),
      child: Text.rich(
        TextSpan(
          style: style,
          children: [
            const TextSpan(text: '↩ Replying to '),
            if (name != null)
              userSpan(
                name,
                look,
                prefix: '@',
                style: style.copyWith(
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFD3D3D8),
                ),
              )
            else
              const TextSpan(text: '@?'),
            const TextSpan(text: ': '),
            ...partSpans(reply.parts, look),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// A system line (joining, connected, errors) or a moderation record.
class ChatLineRow extends StatelessWidget {
  const ChatLineRow(this.line, {required this.look, super.key});

  final ChatLine line;
  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    if (line.style == ChatLineStyle.system) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text.rich(
          TextSpan(children: segSpans(context, line.segs, look)),
          style: look.base.copyWith(
            color: line.error ? ChatColors.error : ChatColors.muted,
            fontStyle: FontStyle.italic,
          ),
        ),
      );
    }
    return _EventBox(
      accent: ChatColors.error,
      tint: ChatColors.error.withValues(alpha: 0.08),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text.rich(
        TextSpan(
          style: look.base.copyWith(
            color: ChatColors.muted,
            fontStyle: FontStyle.italic,
          ),
          children: [
            if (line.icon case final icon?) TextSpan(text: '$icon '),
            ...segSpans(context, line.segs, look),
          ],
        ),
      ),
    );
  }
}

/// A sub, gifted subs, Kicks, a reward or a host: who did what, and the
/// number that matters beneath it.
class ChatCardRow extends StatelessWidget {
  const ChatCardRow(this.card, {required this.look, super.key});

  final ChatCard card;
  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    final accent = ChatColors.card(card.card);
    final tint = accent.withValues(alpha: card.card == 'kicks' ? 0.12 : 0.09);
    final headStyle = look.base.copyWith(
      fontSize: look.fontSize * 1.05,
      color: const Color(0xFFD3D3D8),
    );
    return _EventBox(
      accent: accent,
      tint: tint,
      width: 4,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          Text(
            card.icon,
            style: look.base.copyWith(fontSize: look.fontSize * 1.5, height: 1),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: segSpans(
                      context,
                      card.head,
                      look,
                      userStyle: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: look.fontSize * 1.05,
                        color: ChatColors.text,
                      ),
                    ),
                  ),
                  style: headStyle,
                ),
                if (card.detail.isNotEmpty)
                  Text.rich(
                    TextSpan(
                      children: segSpans(
                        context,
                        card.detail,
                        look,
                        // Inside the detail a recipient is a name, not
                        // another number.
                        userStyle: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: ChatColors.text,
                        ),
                      ),
                    ),
                    style: look.base.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EventBox extends StatelessWidget {
  const _EventBox({
    required this.accent,
    required this.tint,
    required this.padding,
    required this.child,
    this.width = 3,
  });

  final Color accent;
  final Color tint;
  final EdgeInsets padding;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: tint,
      border: Border(
        left: BorderSide(color: accent, width: width),
      ),
    ),
    padding: padding,
    child: child,
  );
}
