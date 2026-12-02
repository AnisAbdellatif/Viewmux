import 'package:material_ui/material_ui.dart';

import '../../../domain/models/kick_chat.dart';
import 'chat_inline.dart';
import 'chat_look.dart';

/// The pinned message, above the chat. Folded away it is one slim line that
/// opens it again: a pin the viewer hid is still live, just out of the way.
class ChatPinBanner extends StatelessWidget {
  const ChatPinBanner({
    required this.pin,
    required this.collapsed,
    required this.onCollapsed,
    required this.look,
    super.key,
  });

  final ChatPin pin;
  final bool collapsed;
  final ValueChanged<bool> onCollapsed;
  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      color: ChatColors.panel,
      border: const Border(
        left: BorderSide(color: ChatColors.kickGreen, width: 3),
        bottom: BorderSide(color: ChatColors.panelBorder),
      ),
    );
    final muted = look.base.copyWith(
      color: ChatColors.muted,
      fontSize: look.fontSize * 0.85,
    );

    if (collapsed) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => onCollapsed(false),
          child: Container(
            decoration: decoration,
            padding: const EdgeInsets.fromLTRB(10, 4, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '📌 Pinned message${pin.by == null ? '' : ' · by ${pin.by}'}',
                    style: muted,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(
                  Icons.expand_more,
                  size: 16,
                  color: ChatColors.muted,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: decoration,
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('📌 ', style: look.base),
          Expanded(
            // A long pin scrolls inside the banner rather than pushing the
            // chat off the column.
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: look.fontSize * 1.5 * 5),
              child: SingleChildScrollView(
                child: Text.rich(
                  TextSpan(
                    style: look.base,
                    children: [
                      userSpan(
                        pin.username ?? '?',
                        look,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: ChatColors.parse(pin.color),
                        ),
                      ),
                      const TextSpan(text: ': '),
                      ...partSpans(pin.parts, look),
                      if (pin.by case final by?)
                        TextSpan(text: '  pinned by $by', style: muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            tooltip: 'Hide pinned message',
            color: ChatColors.muted,
            icon: const Icon(Icons.expand_less),
            onPressed: () => onCollapsed(true),
          ),
        ],
      ),
    );
  }
}
