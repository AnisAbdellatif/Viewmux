import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../chat/web_chat_panel.dart';
import '../player/kick_player.dart';
import '../providers.dart';
import '../../ui/kick/kick_about_section.dart';
import '../../ui/kick/kick_channel_body.dart';
import '../../ui/kick/kick_channel_header.dart';
import '../../ui/kick/kick_theme.dart';
import '../../ui/kick/kick_tracker_section.dart';
import 'web_sidebar.dart';
import '../open_external.dart';
import 'kick_header.dart';

/// `/<slug>`: the stream, its header, About, and the chat beside (>= 1024 px)
/// or below it.
class ChannelPage extends ConsumerStatefulWidget {
  const ChannelPage({required this.slug, super.key});
  final String slug;

  @override
  ConsumerState<ChannelPage> createState() => _ChannelPageState();
}

class _ChannelPageState extends ConsumerState<ChannelPage> {
  bool _chatOpen = true;

  @override
  Widget build(BuildContext context) {
    final slug = widget.slug;
    final stream = ref.watch(kickStreamProvider(slug));
    web.document.title = '${stream.value?.name ?? slug} - Viewmux';
    return Scaffold(
      backgroundColor: kickPage,
      body: Column(
        children: [
          const KickHeader(),
          Expanded(
            child: switch (stream) {
              AsyncError(:final error) => _Unavailable(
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
    return KickChannelBody(
      stage: KickPlayer(slug: slug),
      header: stream == null
          ? const SizedBox.shrink()
          : KickChannelHeader(
              slug: slug,
              name: stream.name,
              title: stream.title,
              avatarUrl: stream.avatarUrl,
              actions: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: kickGreen,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () =>
                        openExternal(Uri.parse('https://kick.com/$slug')),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open on Kick'),
                  ),
                ],
              ),
            ),
      stats: KickTrackerSection(slug: slug),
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
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.tv_off_outlined, size: 40, color: kickMuted),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            children: [
              OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
              FilledButton(
                onPressed: () => Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/',
                  (_) => false,
                ),
                child: const Text('Back to home'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
