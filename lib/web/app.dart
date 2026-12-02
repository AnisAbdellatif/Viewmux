import 'package:material_ui/material_ui.dart';

import '../ui/kick/rewards/kick_rewards_widgets.dart';
import 'pages/channel_page.dart';
import 'pages/home_page.dart';
import 'pages/vod_page.dart';

/// The URL is the navigation: `/` is the home, `/<channel>` a channel,
/// `/<channel>/videos/<uuid>` a past broadcast. There is no address bar of our
/// own.
class WebApp extends StatelessWidget {
  const WebApp({super.key});

  static final _slug = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static Route<void> _route(RouteSettings settings) {
    final segments =
        (Uri.tryParse(settings.name ?? '/')?.pathSegments ?? const [])
            .where((s) => s.isNotEmpty)
            .toList();
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => switch (segments) {
        [final slug] when _slug.hasMatch(slug) => ChannelPage(
          slug: slug,
          key: ValueKey(slug),
        ),
        [final slug, 'videos', final uuid]
            when _slug.hasMatch(slug) && _uuid.hasMatch(uuid) =>
          VodPage(
            channel: slug.toLowerCase(),
            uuid: uuid.toLowerCase(),
            key: ValueKey(uuid),
          ),
        _ => const HomePage(),
      },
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
