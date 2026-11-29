import 'package:flutter/material.dart';

/// STUB — the chat task replaces this. The chat column for [channel]: message
/// list, pin, composer (read-only here: no sign-in on the web build yet).
class WebKickChatPanel extends StatelessWidget {
  const WebKickChatPanel({required this.channel, this.onClose, super.key});
  final String channel;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) =>
      Center(child: Text('chat: $channel'));
}
