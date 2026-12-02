import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/kick_chat_controller.dart';
import 'moderation_log_list.dart';

/// The session moderation log for one tab's Kick chat.
class ChatModerationLog extends ConsumerWidget {
  const ChatModerationLog({required this.tabId, super.key});

  final int tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ModerationLogList(
    entries: ref.watch(kickChatProvider(tabId).select((s) => s.modLog)),
  );
}
