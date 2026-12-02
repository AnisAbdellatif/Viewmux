import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../domain/models/kick_chat.dart';
import '../controllers/kick_chat_state.dart';
import 'chat_inline.dart';
import 'chat_look.dart';

/// A user card, floating where its name was clicked.
///
/// Drawn in the app's overlay, so it can spill over the video beside the
/// chat column — the webview this replaced was a native view nothing Flutter
/// drew could cover. A tap anywhere else or Escape closes it.
class ChatUserCardLayer extends StatelessWidget {
  const ChatUserCardLayer({
    required this.card,
    required this.anchor,
    required this.look,
    required this.onClose,
    super.key,
  });

  final OpenUserCard card;

  /// Where the name was clicked, in the overlay's coordinates.
  final Offset anchor;
  final ChatLook look;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return CustomSingleChildLayout(
      delegate: _NearAnchor(anchor),
      child: TapRegion(
        onTapOutside: (_) => onClose(),
        child: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              onClose();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: ChatUserCardView(card: card, look: look, onClose: onClose),
        ),
      ),
    );
  }
}

/// Below the click if it fits, above it if not, and always inside the
/// window.
class _NearAnchor extends SingleChildLayoutDelegate {
  const _NearAnchor(this.anchor);

  final Offset anchor;

  static const _margin = 8.0;
  static const _gap = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: 320,
        maxHeight: (constraints.maxHeight - 2 * _margin).clamp(
          0,
          constraints.maxHeight,
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final left = (anchor.dx - child.width / 2).clamp(
      _margin,
      (size.width - child.width - _margin).clamp(_margin, double.infinity),
    );
    var top = anchor.dy + _gap;
    if (top + child.height > size.height - _margin) {
      top = anchor.dy - child.height - _gap;
    }
    top = top.clamp(
      _margin,
      (size.height - child.height - _margin).clamp(_margin, double.infinity),
    );
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_NearAnchor oldDelegate) => anchor != oldDelegate.anchor;
}

/// The card itself: who they are by Kick's account, and what they have said
/// in this chat since it was opened.
class ChatUserCardView extends StatelessWidget {
  const ChatUserCardView({
    required this.card,
    required this.look,
    required this.onClose,
    super.key,
  });

  final OpenUserCard card;
  final ChatLook look;
  final VoidCallback onClose;

  static const _avatar = 44.0;

  @override
  Widget build(BuildContext context) {
    final data = card.card;
    final style = look.base.copyWith(fontSize: 13);
    final muted = style.copyWith(color: ChatColors.muted, fontSize: 12);
    final flags = [
      if (data?.isChannelOwner ?? false) 'Broadcaster',
      if (data?.isModerator ?? false) 'Moderator',
      if (data?.isStaff ?? false) 'Kick staff',
      if (data?.verified ?? false) 'Verified',
      if (data?.banned ?? false) 'Banned',
    ];
    final months = data?.subscribedFor ?? 0;
    final localizations = MaterialLocalizations.of(context);

    return Material(
      color: ChatColors.panel,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: ChatColors.panelBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipOval(
                  child: SizedBox.square(
                    dimension: _avatar,
                    child: switch (data?.profilePic) {
                      final url? => ChatImage(
                        url: url,
                        height: _avatar,
                        width: _avatar,
                      ),
                      _ => const ColoredBox(color: ChatColors.panelBorder),
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data?.username ?? card.username,
                        style: style.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (data?.followers case final followers?)
                        Text(
                          '${localizations.formatDecimal(followers)} '
                          'follower${followers == 1 ? '' : 's'}',
                          style: muted,
                        ),
                      if (flags.isNotEmpty)
                        Text(flags.join(' · '), style: muted),
                    ],
                  ),
                ),
                IconButton(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Close',
                  color: ChatColors.muted,
                  icon: const Icon(Icons.close),
                  onPressed: onClose,
                ),
              ],
            ),
            if (card.loading)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('Loading...', style: muted),
              ),
            if (card.error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(switch (error) {
                  UserCardError.notFound =>
                    'Kick has no record of this user in this chat.',
                  UserCardError.unavailable =>
                    'Could not load this user right now.',
                }, style: muted.copyWith(color: ChatColors.error)),
              ),
            if (data != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  _Fact(
                    'Subscribed for',
                    months > 0
                        ? '$months month${months == 1 ? '' : 's'}'
                        : 'Not subscribed',
                    style: style,
                  ),
                  _Fact(
                    'Followed',
                    data.followingSince == null
                        ? 'Not following'
                        : ChatLook.date(data.followingSince),
                    style: style,
                  ),
                  _Fact(
                    'Joined on',
                    data.createdAt == null
                        ? '—'
                        : ChatLook.date(data.createdAt),
                    style: style,
                  ),
                  _Fact('Messages here', '${card.count}', style: style),
                ],
              ),
              if (data.badges.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final badge in data.badges)
                      ChatBadgeIcon(badge, size: 20),
                  ],
                ),
              ],
              if (data.bio case final bio? when bio.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(bio, style: style.copyWith(color: ChatColors.muted)),
              ],
            ],
            const SizedBox(height: 12),
            Text(
              'Recent messages',
              style: muted.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            if (card.history.isEmpty)
              Text('Nothing since this chat was opened.', style: muted)
            else
              for (final entry in card.history)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text.rich(
                    TextSpan(
                      style: style,
                      children: [
                        TextSpan(
                          text:
                              '${look.time(entry.createdAt, seconds: false)} ',
                          style: const TextStyle(color: ChatColors.timestamp),
                        ),
                        ...partSpans(entry.parts, look),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {required this.style});

  final String label;
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: style.copyWith(color: ChatColors.muted, fontSize: 11)),
      Text(value, style: style),
    ],
  );
}
