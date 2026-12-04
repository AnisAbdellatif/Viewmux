import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../chat/web_chat_panel.dart';
import '../data/web_kick_api.dart';
import '../player/kick_player.dart';
import '../providers.dart';
import '../../ui/kick/kick_about_section.dart';
import '../../ui/kick/kick_channel_body.dart';
import '../../ui/kick/kick_channel_header.dart';
import '../../ui/kick/kick_data.dart';
import '../../ui/kick/kick_offline_stage.dart';
import '../../ui/kick/kick_theme.dart';
import '../../ui/kick/kick_tracker_section.dart';
import '../../ui/kick/kick_videos_section.dart';
import 'web_sidebar.dart';
import '../open_external.dart';
import 'kick_header.dart';
import 'kick_unavailable.dart';

/// `/<slug>`: the stream, its header, About, and the chat beside (>= 1024 px)
/// or below it. An offline channel shows its page with past broadcasts in
/// place of the stream.
class ChannelPage extends ConsumerStatefulWidget {
  const ChannelPage({required this.slug, super.key});
  final String slug;

  @override
  ConsumerState<ChannelPage> createState() => _ChannelPageState();
}

class _ChannelPageState extends ConsumerState<ChannelPage> {
  bool _chatOpen = true;
  bool _theaterMode = false;

  @override
  Widget build(BuildContext context) {
    final slug = widget.slug;
    final stream = ref.watch(kickStreamProvider(slug));
    final status = ref.watch(kickLiveStatusProvider(slug)).value;
    final theaterMode = stream is! AsyncError && _theaterMode;
    web.document.title =
        '${stream.value?.name ?? status?.name ?? slug} - Viewmux';
    return Scaffold(
      backgroundColor: kickPage,
      body: Column(
        children: [
          if (!theaterMode) const KickHeader(),
          Expanded(
            child: switch (stream) {
              AsyncError(error: WebKickOffline()) => LayoutBuilder(
                builder: _layout,
              ),
              AsyncError(:final error) => KickUnavailable(
                message: '$error',
                onRetry: () => ref.invalidate(kickStreamProvider(slug)),
              ),
              _ => LayoutBuilder(builder: _layout),
            },
          ),
        ],
      ),
    );
  }

  Widget _layout(BuildContext context, BoxConstraints box) {
    final slug = widget.slug;
    final stream = ref.watch(kickStreamProvider(slug)).value;
    final offline = ref.watch(kickStreamProvider(slug)).error is WebKickOffline;
    final status = ref.watch(kickLiveStatusProvider(slug)).value;
    final kickUrl = Uri.parse('https://kick.com/$slug');
    return KickChannelBody(
      stage: offline
          ? KickOfflineStage(
              name: status?.name ?? slug,
              live: status?.isLive ?? false,
              onWatchLive: () => ref.invalidate(kickStreamProvider(slug)),
            )
          : KickPlayer(
              slug: slug,
              theaterMode: _theaterMode,
              onToggleTheaterMode: () =>
                  setState(() => _theaterMode = !_theaterMode),
            ),
      header: offline
          ? KickChannelHeader(
              slug: slug,
              name: status?.name ?? slug,
              title: '',
              avatarUrl: status?.avatarUrl,
              live: false,
              subtitle: 'Offline',
              actions: [openOnKickButton(kickUrl)],
            )
          : stream == null
          ? const SizedBox.shrink()
          : KickChannelHeader(
              slug: slug,
              name: stream.name,
              title: stream.title,
              avatarUrl: stream.avatarUrl,
              actions: [openOnKickButton(kickUrl)],
            ),
      stats: KickTrackerSection(slug: slug),
      videos: KickVideosSection(
        channel: slug,
        onOpen: (v) => Navigator.pushNamed(context, '/$slug/videos/${v.uuid}'),
      ),
      about: KickAboutSection(
        channel: slug,
        fallbackBio: stream?.bio,
        onOpenLink: openExternal,
      ),
      chat: WebKickChatPanel(
        channel: slug,
        onClose: () => setState(() => _chatOpen = false),
      ),
      nav: WebSidebar(currentSlug: slug),
      chatOpen: _chatOpen,
      onOpenChat: () => setState(() => _chatOpen = true),
      theaterMode: !offline && _theaterMode,
    );
  }
}
