import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../chat/web_chat_panel.dart';
import '../player/kick_player.dart';
import '../providers.dart';
import 'about_section.dart';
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
    final desktop = box.maxWidth >= 1024;
    final chat = WebKickChatPanel(
      channel: slug,
      onClose: () => setState(() => _chatOpen = false),
    );
    final stream = ref.watch(kickStreamProvider(slug)).value;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            primary: false,
            children: [
              Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: KickPlayer(slug: slug),
                  ),
                  if (!_chatOpen)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: FilledButton.tonalIcon(
                        onPressed: () => setState(() => _chatOpen = true),
                        icon: const Icon(Icons.chat_outlined),
                        label: const Text('Chat'),
                      ),
                    ),
                ],
              ),
              _ChannelHeader(slug: slug),
              if (!desktop && _chatOpen)
                SizedBox(height: box.maxHeight * .65, child: chat),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: AboutSection(channel: slug, fallbackBio: stream?.bio),
              ),
            ],
          ),
        ),
        if (desktop && _chatOpen) SizedBox(width: 340, child: chat),
      ],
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

class _ChannelHeader extends ConsumerWidget {
  const _ChannelHeader({required this.slug});
  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stream = ref.watch(kickStreamProvider(slug)).value;
    if (stream == null) return const SizedBox.shrink();
    final status = ref.watch(kickLiveStatusProvider(slug)).value;
    final live = status?.live;
    final name = stream.name;
    final title = live?.title?.trim().isNotEmpty == true
        ? live!.title!.trim()
        : stream.title;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final pageUrl = 'https://kick.com/$slug';

    final avatar = Stack(
      clipBehavior: Clip.none,
      children: [
        DecoratedBox(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: kickGreen,
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: CircleAvatar(
              radius: 30,
              backgroundColor: kickSurface,
              foregroundImage: stream.avatarUrl == null
                  ? null
                  : ResizeImage(
                      NetworkImage(stream.avatarUrl!),
                      width: (60 * dpr).ceil(),
                    ),
              child: Text(name.characters.first.toUpperCase()),
            ),
          ),
        ),
        Positioned(
          bottom: -4,
          left: 0,
          right: 0,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: kickGreen,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                child: Text(
                  'LIVE',
                  style: TextStyle(
                    color: Colors.black,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final left = Row(
      children: [
        avatar,
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (status?.verified ?? false)
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: Tooltip(
                        message: 'Verified',
                        child: Icon(Icons.verified, size: 20, color: kickGreen),
                      ),
                    ),
                ],
              ),
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (live != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (live.category case final category?)
                        Text(
                          category,
                          style: const TextStyle(
                            color: kickGreen,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      for (final tag in [?live.language, ...live.tags])
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: kickSurface,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            child: Text(tag),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.groups, size: 18, color: kickGreen),
            const SizedBox(width: 6),
            Text(
              live?.viewerCount == null ? '-' : '${live!.viewerCount}',
              style: const TextStyle(
                color: kickGreen,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Text(' watching'),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Copy channel link',
              icon: const Icon(Icons.share_outlined, size: 20),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: pageUrl));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Channel link copied')),
                  );
                }
              },
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kickGreen,
                foregroundColor: Colors.black,
                minimumSize: const Size(0, 48),
              ),
              onPressed: () => openExternal(Uri.parse(pageUrl)),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open on Kick'),
            ),
          ],
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 900
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: left),
                  const SizedBox(width: 16),
                  right,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [left, const SizedBox(height: 16), right],
              ),
      ),
    );
  }
}
