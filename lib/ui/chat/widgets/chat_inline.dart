import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../domain/models/kick_chat.dart';
import 'chat_look.dart';

/// The pieces chat text is built from — message parts, line segments,
/// badges, names — as inline spans, so a row is one paragraph that wraps
/// the way the web page's does.
///
/// Chat content is untrusted: every part becomes a text span or an image,
/// never anything parsed.

/// A message's content.
List<InlineSpan> partSpans(
  List<ChatPart> parts,
  ChatLook look, {
  TextStyle? style,
}) => [
  for (final part in parts)
    switch (part) {
      ChatTextPart(:final text) => TextSpan(text: text, style: style),
      ChatMentionPart(:final name) when look.isVerified(part) => WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: _Mention(name: name, look: look),
      ),
      ChatMentionPart(:final name) => TextSpan(text: '@$name', style: style),
      ChatEmotePart() => WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: ChatEmote(part, look: look),
      ),
    },
];

/// A line's or a card's text.
List<InlineSpan> segSpans(
  BuildContext context,
  List<ChatSeg> segs,
  ChatLook look, {
  TextStyle? userStyle,
}) => [
  for (final seg in segs)
    switch (seg) {
      ChatTextSeg(:final text) => TextSpan(text: text),
      ChatCountSeg() => TextSpan(text: ChatLook.count(context, seg)),
      ChatUserSeg(:final name) => userSpan(
        name,
        look,
        style:
            userStyle ??
            const TextStyle(
              fontWeight: FontWeight.w700,
              color: ChatColors.text,
            ),
      ),
    },
];

/// A username: a way to their user card when cards are on, plain bold text
/// otherwise. [style] is laid over the look's base style.
InlineSpan userSpan(
  String name,
  ChatLook look, {
  required TextStyle style,
  String prefix = '',
}) {
  final onTap = look.onUserTap;
  if (onTap == null) return TextSpan(text: '$prefix$name', style: style);
  return WidgetSpan(
    alignment: PlaceholderAlignment.baseline,
    baseline: TextBaseline.alphabetic,
    child: _Tappable(
      onTapUp: (details) => onTap(name, details.globalPosition),
      child: Text('$prefix$name', style: look.base.merge(style)),
    ),
  );
}

/// Plain text of [parts], for a tooltip: emotes by name.
String partsText(List<ChatPart> parts) => [
  for (final part in parts)
    switch (part) {
      ChatTextPart(:final text) => text,
      ChatMentionPart(:final name) => '@$name',
      ChatEmotePart(:final name, :final count) =>
        count > 1 ? '$name ×$count' : name,
    },
].join();

class _Mention extends StatelessWidget {
  const _Mention({required this.name, required this.look});

  final String name;
  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    final onTap = look.onUserTap;
    final label = DecoratedBox(
      decoration: BoxDecoration(
        color: ChatColors.kickGreen.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: look.fontSize * 0.25),
        child: Text(
          '@$name',
          style: look.base.copyWith(
            color: ChatColors.kickGreen,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
    if (onTap == null) return label;
    return _Tappable(
      onTapUp: (details) => onTap(name, details.globalPosition),
      child: label,
    );
  }
}

class _Tappable extends StatelessWidget {
  const _Tappable({required this.onTapUp, required this.child});

  final GestureTapUpCallback onTapUp;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: onTapUp,
      child: child,
    ),
  );
}

/// An emote, or a run of one drawn once with its count beside it.
class ChatEmote extends StatelessWidget {
  const ChatEmote(this.part, {required this.look, super.key});

  final ChatEmotePart part;
  final ChatLook look;

  @override
  Widget build(BuildContext context) {
    final image = Tooltip(
      message: part.name,
      child: ChatImage(
        url: part.url,
        height: look.emoteHeight,
        fallback: part.name,
        style: look.base,
      ),
    );
    if (part.count <= 1) return image;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        image,
        Padding(
          padding: EdgeInsets.only(
            left: look.fontSize * 0.1,
            right: look.fontSize * 0.3,
          ),
          child: Text(
            '×${part.count}',
            style: look.base.copyWith(
              color: ChatColors.kickGreen,
              fontWeight: FontWeight.w800,
              fontStyle: FontStyle.italic,
              fontSize: look.fontSize * 0.9,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// A badge before a name: Kick's image, or the small SVG BetterChat drew.
class ChatBadgeIcon extends StatelessWidget {
  const ChatBadgeIcon(this.badge, {required this.size, super.key});

  final ChatBadge badge;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = switch (badge) {
      ChatBadge(:final svg?) => SvgPicture.string(
        svg,
        width: size,
        height: size,
        semanticsLabel: badge.title,
      ),
      ChatBadge(:final image?) => ChatImage(
        url: image,
        height: size,
        width: size,
      ),
      _ => SizedBox.square(dimension: size),
    };
    return badge.title.isEmpty
        ? icon
        : Tooltip(message: badge.title, child: icon);
  }
}

/// The badges a message or card shows, hidden kinds left out.
List<InlineSpan> badgeSpans(List<ChatBadge> badges, ChatLook look) => [
  for (final badge in badges)
    if (!badge.hidden)
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(
          padding: EdgeInsets.only(right: look.fontSize * 0.3),
          child: ChatBadgeIcon(badge, size: look.badgeSize),
        ),
      ),
];

/// A chat image, decoded at the size it is drawn rather than at whatever
/// size Kick serves.
///
/// That is the memory decision of the whole native chat: an emote's
/// `fullsize` file is commonly 112 pixels or more on a side, drawn at 20,
/// and decoding it whole costs about thirty times the pixels. `cacheHeight`
/// (and `cacheWidth`, when the box is square) make the image cache hold the
/// drawn size at the screen's density instead — and key the cache on it, so
/// one emote shared by a hundred rows is one decoded image. Animated images
/// stay animated; each frame is decoded at the reduced size.
class ChatImage extends StatelessWidget {
  const ChatImage({
    required this.url,
    required this.height,
    this.width,
    this.fallback,
    this.style,
    super.key,
  });

  final String url;
  final double height;

  /// Null to keep the image's own aspect ratio, as an emote must.
  final double? width;

  /// Drawn instead when the image cannot be loaded: an emote's name.
  final String? fallback;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return Image.network(
      url,
      height: height,
      width: width,
      cacheHeight: (height * ratio).ceil(),
      cacheWidth: width == null ? null : (width! * ratio).ceil(),
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      excludeFromSemantics: fallback == null,
      semanticLabel: fallback,
      errorBuilder: (context, error, stack) => fallback == null
          ? SizedBox(width: width ?? height, height: height)
          : Text(fallback!, style: style),
    );
  }
}
