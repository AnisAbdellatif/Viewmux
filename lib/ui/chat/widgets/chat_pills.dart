import 'package:material_ui/material_ui.dart';

import '../../../domain/models/kick_chat.dart';
import 'chat_look.dart';

/// Shown while the viewer has scrolled up: how many messages have arrived
/// below since, and a way straight back down to them.
class ChatHoldPill extends StatelessWidget {
  const ChatHoldPill({
    required this.unseen,
    required this.onPressed,
    super.key,
  });

  final int unseen;
  final VoidCallback onPressed;

  /// "3 new messages ↓", or "Jump to latest ↓" before any have.
  static String label(int unseen) => switch (unseen) {
    0 => 'Jump to latest ↓',
    1 => '1 new message ↓',
    > 999 => '999+ new messages ↓',
    _ => '$unseen new messages ↓',
  };

  @override
  Widget build(BuildContext context) => _Pill(
    onPressed: onPressed,
    border: ChatColors.kickGreen.withValues(alpha: 0.5),
    child: Text(
      label(unseen),
      style: const TextStyle(
        color: ChatColors.text,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// The connection, when there is something to say about it: connecting,
/// reconnecting, offline. Nothing when all is well, and nothing once joining
/// has failed — the error line above says why.
class ChatStatusPill extends StatelessWidget {
  const ChatStatusPill(this.status, {super.key});

  final ChatStatus status;

  static bool shows(ChatStatus? status) =>
      status != null &&
      status.state != ChatConnection.failed &&
      status.text.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final dot = switch (status.level) {
      'warn' => ChatColors.amber,
      'offline' => ChatColors.timestamp,
      _ => ChatColors.kickGreen,
    };
    return _Pill(
      border: status.level == 'warn'
          ? ChatColors.amber.withValues(alpha: 0.6)
          : ChatColors.panelBorder,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            child: const SizedBox.square(dimension: 7),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              status.text,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: ChatColors.text, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.border, required this.child, this.onPressed});

  final Color border;
  final Widget child;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: ChatColors.panel,
    elevation: 4,
    shape: StadiumBorder(side: BorderSide(color: border)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: child,
      ),
    ),
  );
}
