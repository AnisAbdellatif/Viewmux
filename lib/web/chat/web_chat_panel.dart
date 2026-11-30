import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../account/account_widgets.dart';
import 'chat_server.dart';

const _line = Color(0xff24272c);

/// The chat column: BetterChat's own page, framed. We own BetterChat, so its
/// `FRAME_ANCESTORS` names this app's origin and there is no second chat
/// implementation to keep in step with it (the desktop app still needs one,
/// since a native view cannot frame a page cheaply).
class WebKickChatPanel extends ConsumerWidget {
  const WebKickChatPanel({required this.channel, this.onClose, super.key});

  final String channel;
  final VoidCallback? onClose;

  /// One factory per server and channel; registering a viewType twice throws,
  /// and a new viewType is what makes the frame reload when the server changes.
  static final _registered = <String>{};

  static String _viewType(ChatServer server, String channel) {
    final type = 'betterchat-${server.name}-$channel';
    if (_registered.add(type)) {
      ui_web.platformViewRegistry.registerViewFactory(type, (int _) {
        // `embed=1` is the page's own flag for a framed copy.
        return web.HTMLIFrameElement()
          ..src = '${server.origin}/${Uri.encodeComponent(channel)}?embed=1'
          ..allow = 'clipboard-write'
          ..referrerPolicy = 'strict-origin-when-cross-origin'
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%';
      });
    }
    return type;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final server = ref.watch(chatServerProvider);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: _line)),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Chat',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                PopupMenuButton<ChatServer>(
                  tooltip: 'Chat server',
                  icon: const Icon(Icons.dns_outlined, size: 18),
                  initialValue: server,
                  onSelected: ref.read(chatServerProvider.notifier).select,
                  itemBuilder: (_) => [
                    for (final s in ChatServer.values)
                      CheckedPopupMenuItem(
                        value: s,
                        checked: s == server,
                        child: Text(s.label),
                      ),
                  ],
                ),
                if (onClose != null)
                  IconButton(
                    tooltip: 'Close chat',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose,
                  ),
              ],
            ),
          ),
          Expanded(
            child: HtmlElementView(
              key: ValueKey(_viewType(server, channel)),
              viewType: _viewType(server, channel),
            ),
          ),
          ChatInput(channel: channel),
        ],
      ),
    );
  }
}
