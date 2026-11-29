import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/chat/widgets/chat_look.dart';
import '../../ui/chat/widgets/chat_pin_banner.dart';
import '../../ui/chat/widgets/chat_user_card.dart';
import 'web_chat_composer.dart';
import 'web_chat_controller.dart';
import 'web_chat_message_list.dart';

/// A Kick channel's live chat for the web page: BetterChat's core runs in the
/// browser, [WebKickChatController] folds its ops, and the shared chat widgets
/// draw them. Read-only.
class WebKickChatPanel extends ConsumerStatefulWidget {
  const WebKickChatPanel({required this.channel, this.onClose, super.key});

  /// The Kick channel slug, e.g. `somechannel`.
  final String channel;
  final VoidCallback? onClose;

  @override
  ConsumerState<WebKickChatPanel> createState() => _WebKickChatPanelState();
}

class _WebKickChatPanelState extends ConsumerState<WebKickChatPanel> {
  final _cardPortal = OverlayPortalController();

  /// Where the open user card is anchored, in the overlay's coordinates.
  Offset? _cardAt;

  WebKickChatController get _chat =>
      ref.read(webKickChatProvider(widget.channel).notifier);

  @override
  void initState() {
    super.initState();
    // Opening the column is the request, as it is for comments. After the
    // frame, because opening moves the provider's state, and doing that while
    // this widget builds would be a rebuild inside a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _chat
        ..closeUserCard()
        ..open(widget.channel);
    });
  }

  void _openCard(String username, Offset global) {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    setState(() => _cardAt = overlay?.globalToLocal(global) ?? global);
    _cardPortal.show();
    _chat.openUserCard(username);
  }

  void _closeCard() {
    _cardPortal.hide();
    setState(() => _cardAt = null);
    _chat.closeUserCard();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chat = ref.watch(
      webKickChatProvider(widget.channel).select(
        (s) => (
          failure: s.failure,
          settings: s.settings,
          verified: s.verified,
          pin: s.pin,
          pinCollapsed: s.pinCollapsed,
        ),
      ),
    );
    final look = ChatLook(
      settings: chat.settings,
      isVerified: (part) => part.verified || chat.verified.contains(part.key),
      onUserTap: chat.settings.userCards ? _openCard : null,
    );

    final Widget body;
    if (chat.failure case final failure?) {
      body = Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          failure,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      );
    } else {
      body = ColoredBox(
        color: look.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (chat.pin case final pin? when chat.settings.showPinned)
              ChatPinBanner(
                pin: pin,
                collapsed: chat.pinCollapsed,
                onCollapsed: _chat.setPinCollapsed,
                look: look,
              ),
            Expanded(
              child: WebChatMessageList(channel: widget.channel, onUserTap: _openCard),
            ),
          ],
        ),
      );
    }

    return Material(
      color: const Color(0xFF090B0F),
      child: OverlayPortal(
        controller: _cardPortal,
        overlayChildBuilder: (context) => Consumer(
          builder: (context, ref, _) {
            final card = ref.watch(
              webKickChatProvider(widget.channel).select((s) => s.userCard),
            );
            final at = _cardAt;
            if (card == null || at == null) return const SizedBox.shrink();
            return Positioned.fill(
              child: ChatUserCardLayer(
                card: card,
                anchor: at,
                look: look,
                onClose: _closeCard,
              ),
            );
          },
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Stream chat',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.onClose != null)
                    IconButton(
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Hide chat',
                      icon: const Icon(Icons.close, color: Color(0xFFA9ADB5)),
                      onPressed: widget.onClose,
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: body),
            WebChatComposer(channel: widget.channel),
          ],
        ),
      ),
    );
  }
}
