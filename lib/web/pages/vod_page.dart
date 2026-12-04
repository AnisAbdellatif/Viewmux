import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../../ui/kick/kick_about_section.dart';
import '../../ui/kick/kick_channel_body.dart';
import '../../ui/kick/kick_channel_header.dart';
import '../../ui/kick/kick_theme.dart';
import '../../ui/kick/kick_tracker_section.dart';
import '../../ui/kick/kick_videos_section.dart';
import '../open_external.dart';
import '../player/kick_player.dart';
import '../providers.dart';
import 'kick_header.dart';
import 'kick_unavailable.dart';
import 'web_sidebar.dart';

/// `/<channel>/videos/<uuid>`: a past broadcast on its channel's page. No chat:
/// the live chat is the channel's present, not this video's (replay is not
/// implemented).
class VodPage extends ConsumerStatefulWidget {
  const VodPage({required this.channel, required this.uuid, super.key});

  final String channel;
  final String uuid;

  @override
  ConsumerState<VodPage> createState() => _VodPageState();
}

class _VodPageState extends ConsumerState<VodPage> {
  bool _theaterMode = false;

  @override
  Widget build(BuildContext context) {
    final channel = widget.channel;
    final uuid = widget.uuid;
    final vodKey = (channel: channel, uuid: uuid);
    final vod = ref.watch(kickVodProvider(vodKey));
    final slug = vod.value?.slug ?? channel;
    final theaterMode = vod is! AsyncError && _theaterMode;
    web.document.title = '${vod.value?.title ?? channel} - Viewmux';
    return Scaffold(
      backgroundColor: kickPage,
      body: Column(
        children: [
          if (!theaterMode) const KickHeader(),
          Expanded(
            child: switch (vod) {
              AsyncError(:final error) => KickUnavailable(
                message: '$error',
                onRetry: () => ref.invalidate(kickVodProvider(vodKey)),
              ),
              _ => KickChannelBody(
                stage: KickPlayer.video(
                  slug: channel,
                  uuid: uuid,
                  theaterMode: _theaterMode,
                  onToggleTheaterMode: () =>
                      setState(() => _theaterMode = !_theaterMode),
                ),
                header: switch (vod.value) {
                  null => const SizedBox.shrink(),
                  final s => KickChannelHeader(
                    slug: s.slug,
                    name: s.name,
                    title: s.title,
                    avatarUrl: s.avatarUrl,
                    live: false,
                    subtitle: 'Past broadcast',
                    actions: [
                      openOnKickButton(
                        Uri.parse('https://kick.com/${s.slug}/videos/$uuid'),
                      ),
                    ],
                  ),
                },
                stats: KickTrackerSection(slug: slug),
                videos: KickVideosSection(
                  channel: slug,
                  currentUuid: uuid,
                  onOpen: (v) => Navigator.pushReplacementNamed(
                    context,
                    '/$slug/videos/${v.uuid}',
                  ),
                ),
                about: KickAboutSection(
                  channel: slug,
                  fallbackBio: vod.value?.bio,
                  onOpenLink: openExternal,
                ),
                nav: WebSidebar(
                  onSelect: (selectedSlug) {
                    if (selectedSlug.toLowerCase() == slug.toLowerCase()) {
                      Navigator.pushReplacementNamed(context, '/$selectedSlug');
                    } else {
                      Navigator.pushNamed(context, '/$selectedSlug');
                    }
                  },
                ),
                theaterMode: _theaterMode,
              ),
            },
          ),
        ],
      ),
    );
  }
}
