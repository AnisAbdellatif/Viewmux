import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// The web build has no sign-in, so the chat is read-only: where the message
/// box would be, a line that says so and links to the channel on kick.com.
class WebChatComposer extends StatelessWidget {
  const WebChatComposer({required this.channel, super.key});

  final String channel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0x1FFFFFFF))),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Sign in on kick.com to chat',
              style: TextStyle(color: Color(0xFFA9ADB5), fontSize: 13),
            ),
          ),
          TextButton(
            // noopener so the new page cannot reach back through window.opener.
            onPressed: () => web.window.open(
              'https://kick.com/${Uri.encodeComponent(channel)}',
              '_blank',
              'noopener',
            ),
            child: const Text('Open on Kick'),
          ),
        ],
      ),
    );
  }
}
