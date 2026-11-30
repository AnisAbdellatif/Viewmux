import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Kick's own logo: the "K" mark when [compact], the KICK wordmark otherwise.
class KickLogo extends StatelessWidget {
  const KickLogo({super.key, this.compact = false, this.height = 24});

  final bool compact;
  final double height;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    compact ? 'assets/kick/kick-k.svg' : 'assets/kick/kick-wordmark.svg',
    height: height,
    semanticsLabel: 'Kick',
  );
}
