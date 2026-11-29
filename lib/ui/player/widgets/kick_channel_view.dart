import 'package:flutter/material.dart';

import '../../auth/widgets/kick_account_button.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../domain/models/kick_follow.dart';
import '../../../domain/models/media_ref.dart';
import '../../chat/widgets/kick_chat_panel.dart';
import '../controllers/playback_controller.dart';
import '../controllers/video_loader.dart';
import 'video_title_bar.dart';

const _page = Color(0xff090b0f);
const _surface = Color(0xff181b1f);
const _line = Color(0xff24272c);
const _green = Color(0xff53fc18);

class KickChannelView extends ConsumerStatefulWidget {
  const KickChannelView({
    required this.tabId,
    required this.channel,
    required this.stage,
    super.key,
  });
  final int tabId;
  final String channel;
  final Widget stage;

  @override
  ConsumerState<KickChannelView> createState() => _KickChannelViewState();
}

class _KickChannelViewState extends ConsumerState<KickChannelView> {
  bool _chatOpen = true;
  bool? _expanded;

  Future<void> _findChannel() async {
    final slug = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Kick channel'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Channel name'),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9_-]')),
          ],
          onSubmitted: (s) {
            if (s.isNotEmpty) Navigator.pop(ctx, s);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (mounted && slug != null) {
      await ref
          .read(videoLoaderProvider(widget.tabId).notifier)
          .load(MediaRef.kick(slug));
    }
  }

  @override
  Widget build(BuildContext context) {
    final kickAuth = ref.watch(kickAuthProvider);
    final bio = ref.watch(
      playbackProvider(widget.tabId).select((s) => s.video?.bio),
    );
    return Material(
      color: _page,
      child: LayoutBuilder(
        builder: (context, box) {
          final desktop = box.maxWidth >= 1024;
          final expanded = _expanded ?? box.maxWidth >= 1280;
          final chat = KickChatPanel(
            channel: widget.channel,
            tabId: widget.tabId,
            onClose: () => setState(() => _chatOpen = false),
          );
          final info = Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Chip(
                      label: Text(
                        'LIVE',
                        style: TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      backgroundColor: _green,
                      visualDensity: VisualDensity.compact,
                    ),
                    KickFollowButton(channel: widget.channel),
                    const OutlinedButton(
                      onPressed: null,
                      child: Text('Subscribe'),
                    ),
                    IconButton(
                      tooltip: 'Copy channel link',
                      icon: const Icon(Icons.share_outlined),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text: 'https://kick.com/${widget.channel}',
                          ),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Channel link copied'),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'About ${widget.channel}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          bio == null || bio.trim().isEmpty
                              ? 'No channel description available.'
                              : bio,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
          return Column(
            children: [
              Container(
                height: 60,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: _line)),
                ),
                child: Row(
                  children: [
                    if (desktop)
                      IconButton(
                        tooltip: expanded
                            ? 'Collapse navigation'
                            : 'Expand navigation',
                        icon: const Icon(Icons.menu),
                        onPressed: () => setState(() => _expanded = !expanded),
                      ),
                    Text(
                      box.maxWidth < 768 ? 'K' : 'KICK',
                      semanticsLabel: 'Kick',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 30,
                        letterSpacing: -2,
                        color: _green,
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 300),
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.search, size: 18),
                            label: const Text('Find channel'),
                            onPressed: _findChannel,
                          ),
                        ),
                      ),
                    ),
                    if (box.maxWidth >= 600) const KickAccountButton(),
                    Tooltip(
                      message: kickAuth.value != null
                          ? 'Connected as @${kickAuth.value?.username ?? 'Kick User'}'
                          : 'Kick accounts are not connected',
                      child: Icon(
                        kickAuth.value != null
                            ? Icons.account_circle
                            : Icons.account_circle_outlined,
                        color: kickAuth.value != null ? _green : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (desktop) _Sidebar(expanded: expanded),
                    Expanded(
                      child: ListView(
                        primary: false,
                        children: [
                          Stack(
                            children: [
                              AspectRatio(
                                aspectRatio: 16 / 9,
                                child: widget.stage,
                              ),
                              if (!_chatOpen)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: FilledButton.tonalIcon(
                                    onPressed: () =>
                                        setState(() => _chatOpen = true),
                                    icon: const Icon(Icons.chat_outlined),
                                    label: const Text('Chat'),
                                  ),
                                ),
                            ],
                          ),
                          VideoTitleBar(
                            tabId: widget.tabId,
                            channelHeader: true,
                          ),
                          if (!desktop && _chatOpen)
                            SizedBox(height: box.maxHeight * .65, child: chat),
                          info,
                        ],
                      ),
                    ),
                    if (desktop && _chatOpen) SizedBox(width: 340, child: chat),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.expanded});
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String label) => Tooltip(
      message: label,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            SizedBox(width: 55, child: Icon(icon, size: 21)),
            if (expanded) Expanded(child: Text(label)),
          ],
        ),
      ),
    );
    return Container(
      width: expanded ? 256 : 56,
      decoration: const BoxDecoration(
        border: Border(right: BorderSide(color: _line)),
      ),
      child: ListView(
        primary: false,
        children: [
          row(Icons.home_outlined, 'Home'),
          row(Icons.explore_outlined, 'Browse'),
          row(Icons.favorite_border, 'Following'),
          row(Icons.calendar_today_outlined, 'Events'),
          const Divider(color: _line),
          if (expanded)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Following',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          row(Icons.person_outline, 'Connect an account to see follows'),
          if (expanded)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Recommended · preview',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          for (final (name, category, icon) in [
            ('Studio North', 'Music', Icons.headphones),
            ('Pixel Arcade', 'Gaming', Icons.sports_esports_outlined),
            ('Field Notes', 'IRL', Icons.landscape_outlined),
          ])
            Tooltip(
              message: 'Sample channel: $name',
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: _surface,
                      child: Icon(icon, size: 18),
                    ),
                    if (expanded) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name),
                            Text(
                              category,
                              style: const TextStyle(
                                color: Color(0xffa9adb5),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class KickFollowButton extends ConsumerWidget {
  const KickFollowButton({required this.channel, super.key});

  final String channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFollowed = ref.watch(
      preferencesProvider.select(
        (p) => p.kickFollows.any((f) => f.slug == channel.toLowerCase()),
      ),
    );
    return Tooltip(
      message: isFollowed ? 'Unfollow channel' : 'Follow channel',
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: isFollowed ? _surface : _green,
          foregroundColor: isFollowed ? Colors.white : Colors.black,
          side: isFollowed ? const BorderSide(color: _line) : null,
        ),
        onPressed: () {
          ref
              .read(preferencesProvider.notifier)
              .toggleKickFollow(KickFollow(slug: channel, name: channel));
        },
        child: Text(isFollowed ? 'Following' : 'Follow'),
      ),
    );
  }
}
