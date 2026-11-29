import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../config.dart';

const _line = Color(0xff24272c);

/// The chat column: BetterChat's own page, framed. We own BetterChat, so its
/// `FRAME_ANCESTORS` names this app's origin and there is no second chat
/// implementation to keep in step with it (the desktop app still needs one,
/// since a native view cannot frame a page cheaply).
class WebKickChatPanel extends StatelessWidget {
  const WebKickChatPanel({required this.channel, this.onClose, super.key});

  final String channel;
  final VoidCallback? onClose;

  /// One factory per channel; registering a viewType twice throws.
  static final _registered = <String>{};

  static String _viewType(String channel) {
    final type = 'betterchat-$channel';
    if (_registered.add(type)) {
      ui_web.platformViewRegistry.registerViewFactory(type, (int _) {
        // `embed=1` is the page's own flag for a framed copy.
        return web.HTMLIFrameElement()
          ..src = '$betterChatUrl/${Uri.encodeComponent(channel)}?embed=1'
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
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: _line)),
      ),
      child: Column(
        children: [
          if (onClose != null)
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
                  IconButton(
                    tooltip: 'Close chat',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
          Expanded(child: HtmlElementView(viewType: _viewType(channel))),
        ],
      ),
    );
  }
}
