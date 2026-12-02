import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../../ui/chat/widgets/moderation_log_list.dart';
import '../../ui/kick/kick_channel_body.dart' show chatResizing;
import '../account/account_widgets.dart';
import 'chat_server.dart';
import 'embed_moderation.dart';

const _line = Color(0xff24272c);

/// The chat column: BetterChat's own page, framed. We own BetterChat, so its
/// `FRAME_ANCESTORS` names this app's origin and there is no second chat
/// implementation to keep in step with it (the desktop app still needs one,
/// since a native view cannot frame a page cheaply). When framed with `parent`,
/// the page posts moderation log events back over `window.postMessage` to be
/// drawn in the Moderation tab.
class WebKickChatPanel extends ConsumerStatefulWidget {
  const WebKickChatPanel({required this.channel, this.onClose, super.key});

  final String channel;
  final VoidCallback? onClose;

  /// One factory per server and channel; registering a viewType twice throws,
  /// and a new viewType is what makes the frame reload when the server changes.
  static final _registered = <String>{};
  static final _frames = <String, web.HTMLIFrameElement>{};

  static String _viewType(ChatServer server, String channel) {
    final type = 'betterchat-${server.name}-$channel';
    if (_registered.add(type)) {
      ui_web.platformViewRegistry.registerViewFactory(type, (int _) {
        // `embed=1` is the page's own flag for a framed copy. `parent` names
        // this app's origin so the page posts moderation entries to exactly
        // it (BetterChat docs/embed-protocol.md); it also checks it against
        // the real framing origin.
        final frame = web.HTMLIFrameElement()
          ..src =
              '${server.origin}/${Uri.encodeComponent(channel)}?embed=1&parent=${Uri.encodeComponent(web.window.location.origin)}'
          ..allow = 'clipboard-write'
          ..referrerPolicy = 'strict-origin-when-cross-origin'
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%';
        // Frames are cached for the page's life, so this listener is too.
        chatResizing.addListener(
          () => frame.style.pointerEvents = chatResizing.value ? 'none' : '',
        );
        _frames[type] = frame;
        return frame;
      });
    }
    return type;
  }

  @override
  ConsumerState<WebKickChatPanel> createState() => _WebKickChatPanelState();
}

class _WebKickChatPanelState extends ConsumerState<WebKickChatPanel> {
  bool _moderation = false;
  StreamSubscription<web.MessageEvent>? _messages;

  @override
  void initState() {
    super.initState();
    _messages = web.EventStreamProviders.messageEvent
        .forTarget(web.window)
        .listen(_onMessage);
  }

  @override
  void dispose() {
    _messages?.cancel();
    super.dispose();
  }

  void _onMessage(web.MessageEvent event) {
    final server = ref.read(chatServerProvider);
    final type = WebKickChatPanel._viewType(server, widget.channel);
    final frame = WebKickChatPanel._frames[type];
    if (frame == null) return;
    if (event.origin != server.origin) return;

    // Only our own frame, from the server we framed; every field is validated in parseEmbedMessage.
    final source = event.source;
    final window = frame.contentWindow;
    if (source == null ||
        window == null ||
        !(source as JSAny).strictEquals(window as JSAny).toDart) {
      return;
    }

    final message = parseEmbedMessage(event.data.dartify(), DateTime.now());
    if (message != null) {
      ref.read(webModLogProvider(type).notifier).receive(message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final server = ref.watch(chatServerProvider);
    final type = WebKickChatPanel._viewType(server, widget.channel);
    final log = ref.watch(webModLogProvider(type));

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
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Chat')),
                        ButtonSegment(value: true, label: Text('Moderation')),
                      ],
                      selected: {_moderation},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) =>
                          setState(() => _moderation = s.first),
                      style: SegmentedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: const Color(0xFFA9ADB5),
                        selectedForegroundColor: Colors.black,
                        selectedBackgroundColor: const Color(0xFF53FC18),
                      ),
                    ),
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
                if (widget.onClose != null)
                  IconButton(
                    tooltip: 'Close chat',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: widget.onClose,
                  ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                HtmlElementView(key: ValueKey(type), viewType: type),
                // The log is drawn over the frame rather than swapping it out,
                // so the frame stays painted and its chat session keeps running.
                if (_moderation)
                  ColoredBox(
                    color: const Color(0xFF090B0F),
                    child: ModerationLogList(
                      entries: log.entries,
                      emptyText: log.ready
                          ? 'No moderation actions since you opened this chat.'
                          : 'This chat server does not send moderation events yet.',
                    ),
                  ),
              ],
            ),
          ),
          ChatInput(channel: widget.channel),
        ],
      ),
    );
  }
}
