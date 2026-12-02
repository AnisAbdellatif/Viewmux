import 'package:material_ui/material_ui.dart';

import '../../../domain/models/kick_chat.dart';

/// Opens a user card for a name, anchored where it was clicked.
typedef ChatUserTap = void Function(String username, Offset globalPosition);

/// BetterChat's palette, taken from its stylesheet so the native chat reads
/// like the page it replaces. The background is the viewer's setting.
abstract final class ChatColors {
  static const text = Color(0xFFEFEFF1);
  static const muted = Color(0xFFADADB8);
  static const timestamp = Color(0xFF7D8085);
  static const kickGreen = Color(0xFF53FC18);
  static const error = Color(0xFFFF6B6B);
  static const panel = Color(0xFF1B2126);
  static const panelBorder = Color(0xFF2F3A41);
  static const amber = Color(0xFFFFB020);

  /// A card's accent: its left border, its tint and its number.
  static Color card(String kind) => switch (kind) {
    'gift' => const Color(0xFFC85CFF),
    'host' => const Color(0xFF3EA6FF),
    'reward' => const Color(0xFFFFB648),
    _ => kickGreen,
  };

  /// A CSS hex colour from the core — `#rgb`, `#rgba`, `#rrggbb` or
  /// `#rrggbbaa`, alpha last — or [fallback] for anything else.
  static Color parse(String css, [Color fallback = kickGreen]) {
    if (!css.startsWith('#')) return fallback;
    var hex = css.substring(1);
    if (hex.length == 3 || hex.length == 4) {
      hex = [for (final c in hex.split('')) '$c$c'].join();
    }
    if (hex.length == 6) hex = '${hex}ff';
    if (hex.length != 8) return fallback;
    final rgba = int.tryParse(hex, radix: 16);
    if (rgba == null) return fallback;
    return Color(((rgba & 0xFF) << 24) | (rgba >> 8));
  }
}

/// How the chat is drawn: the viewer's settings turned into sizes and text
/// styles, plus what every row needs to know — which mentions are verified,
/// and where a clicked name goes.
@immutable
final class ChatLook {
  ChatLook({required this.settings, required this.isVerified, this.onUserTap})
    : base = TextStyle(
        fontSize: settings.fontSize,
        fontFamily: settings.fontFamilies.firstOrNull,
        fontFamilyFallback: settings.fontFamilies.skip(1).toList(),
        height: 1.5,
        color: ChatColors.text,
      );

  final ChatViewSettings settings;
  final bool Function(ChatMentionPart part) isVerified;

  /// Null when user cards are off: names are then plain text.
  final ChatUserTap? onUserTap;

  /// Every chat text starts from this.
  final TextStyle base;

  double get fontSize => settings.fontSize;

  /// BetterChat's em-based sizes, so badges and emotes scale with the font.
  double get emoteHeight => fontSize * 1.7;
  double get badgeSize => fontSize * 1.23;

  Color get background => ChatColors.parse(settings.background, Colors.black);

  /// `HH:mm` or `HH:mm:ss` in local time, as the web page draws them; empty
  /// for a timestamp that does not parse.
  String time(String? iso, {bool? seconds}) {
    final at = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (at == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    final base = '${two(at.hour)}:${two(at.minute)}';
    return (seconds ?? settings.timestampSeconds)
        ? '$base:${two(at.second)}'
        : base;
  }

  /// "1,204 viewers": the number grouped in the viewer's locale, then the
  /// singular or plural unit.
  static String count(BuildContext context, ChatCountSeg seg) {
    final n = seg.n;
    final number = n == n.roundToDouble()
        ? MaterialLocalizations.of(context).formatDecimal(n.round())
        : '$n';
    return '$number ${n == 1 ? seg.unit : seg.units}';
  }

  /// "Jan 2, 2023", for the facts on a user card.
  static String date(String? iso) {
    final at = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (at == null) return '';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[at.month - 1]} ${at.day}, ${at.year}';
  }
}
