import 'package:flutter/material.dart';

import '../ui/kick/rewards/kick_rewards_widgets.dart';
import 'pages/channel_page.dart';
import 'pages/home_page.dart';

/// The URL is the navigation: `/` is the home, `/<channel>` a channel. There
/// is no address bar of our own.
class WebApp extends StatelessWidget {
  const WebApp({super.key});

  static final _slug = RegExp(r'^[A-Za-z0-9_-]+$');

  static Route<void> _route(RouteSettings settings) {
    final path = Uri.tryParse(settings.name ?? '/')?.path ?? '/';
    final slug = path.startsWith('/') ? path.substring(1) : path;
    return MaterialPageRoute<void>(
      settings: settings,
      // Anything that is not a single channel name is the home page.
      builder: (_) => _slug.hasMatch(slug)
          ? ChannelPage(slug: slug, key: ValueKey(slug))
          : const HomePage(),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Viewmux',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xFFCC2B36),
      brightness: Brightness.dark,
      useMaterial3: true,
    ),
    builder: (context, child) => KickRewardsListener(child: child!),
    onGenerateRoute: _route,
  );
}
