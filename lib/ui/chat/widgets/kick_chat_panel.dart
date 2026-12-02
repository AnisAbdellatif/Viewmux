import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../controllers/kick_chat_controller.dart';
import 'channel_points.dart';
import 'chat_composer.dart';
import 'chat_look.dart';
import 'chat_message_list.dart';
import 'chat_moderation_log.dart';
import 'chat_pin_banner.dart';
import 'chat_user_card.dart';

/// A Kick channel's live chat, in the column beside the video where YouTube
/// videos show their comments.
///
/// Drawn natively from BetterChat's own chat logic, which runs headless in
/// the tab's [KickChatController]. The chat belongs to the tab, so switching
/// tabs or closing the column does not start it over; this widget only draws
/// it.
class KickChatPanel extends ConsumerStatefulWidget {
  const KickChatPanel({
    required this.channel,
    required this.tabId,
    required this.onClose,
    super.key,
  });

  /// The Kick channel slug, e.g. `somechannel`.
  final VoidCallback onClose;
  final String channel;
  final int tabId;

  @override
  ConsumerState<KickChatPanel> createState() => _KickChatPanelState();
}

class _KickChatPanelState extends ConsumerState<KickChatPanel> {
  final _cardPortal = OverlayPortalController();

  /// View state; the log itself is in the tab's chat state so switching back
  /// and forth loses nothing.
  bool _moderation = false;

  /// Where the open user card is anchored, in the overlay's coordinates.
  Offset? _cardAt;

  KickChatController get _chat =>
      ref.read(kickChatProvider(widget.tabId).notifier);

  @override
  void initState() {
    super.initState();
    // Opening the column is the request, as it is for comments. After the
    // frame, because opening moves the provider's state, and doing that while
    // this widget builds would be a rebuild inside a build.
    //
    // A card left open when the tab was switched away has lost the spot it
    // was anchored to, so it closes rather than reappearing somewhere else.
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
      kickChatProvider(widget.tabId).select(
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
            if (chat.pin case final pin?
                when !_moderation && chat.settings.showPinned)
              ChatPinBanner(
                pin: pin,
                collapsed: chat.pinCollapsed,
                onCollapsed: _chat.setPinCollapsed,
                look: look,
              ),
            Expanded(
              // A stack, so the list keeps its scroll position and hold
              // while the log is shown.
              child: IndexedStack(
                index: _moderation ? 1 : 0,
                sizing: StackFit.expand,
                children: [
                  ChatMessageList(tabId: widget.tabId, onUserTap: _openCard),
                  ChatModerationLog(tabId: widget.tabId),
                ],
              ),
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
              kickChatProvider(widget.tabId).select((s) => s.userCard),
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
            ChatComposer(
              signedIn: ref.watch(
                kickAuthProvider.select((a) => a.value != null),
              ),
              accessory: ChannelPointsPill(channel: widget.channel),
              emotes: kickEmotesProvider(widget.channel),
              onSend: ref.read(kickChatProvider(widget.tabId).notifier).send,
            ),
          ],
        ),
      ),
    );
  }
}
