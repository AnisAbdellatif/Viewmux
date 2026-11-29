import 'dart:async';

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
import 'kick_about_section.dart';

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
                KickAboutSection(channel: widget.channel, fallbackBio: bio),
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
                    if (desktop)
                      _Sidebar(
                        tabId: widget.tabId,
                        channel: widget.channel,
                        expanded: expanded,
                      ),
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
                          _ChannelHeader(
                            tabId: widget.tabId,
                            channel: widget.channel,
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

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.tabId,
    required this.channel,
    required this.expanded,
  });
  final int tabId;
  final String channel;
  final bool expanded;

  static String _viewers(int n) => n >= 1000
      ? '${(n / 1000).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')}K'
      : '$n';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    final signedIn = ref.watch(kickAuthProvider).value != null;
    final hasFollows = ref.watch(
      preferencesProvider.select((p) => p.kickFollows.isNotEmpty),
    );
    final followed = ref.watch(followedChannelsProvider);
    final live =
        [
          for (final c in followed.value ?? const <KickChannelStatus>[])
            if (c.isLive) c,
        ]..sort(
          (a, b) =>
              (b.live?.viewerCount ?? 0).compareTo(a.live?.viewerCount ?? 0),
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
          const Divider(color: _line),
          if (expanded)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Following · live',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          if (!hasFollows)
            row(
              Icons.person_outline,
              signedIn
                  ? 'No followed channels'
                  : 'Connect an account to see follows',
            )
          else if (followed.isLoading && live.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (live.isEmpty)
            row(Icons.nights_stay_outlined, 'No followed channels are live'),
          for (final c in live)
            Tooltip(
              message:
                  '${c.name ?? c.slug}${c.live?.category == null ? '' : ' · ${c.live!.category}'}',
              child: InkWell(
                onTap: c.slug.toLowerCase() == channel.toLowerCase()
                    ? null
                    : () => ref
                          .read(videoLoaderProvider(tabId).notifier)
                          .load(MediaRef.kick(c.slug)),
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
                        backgroundImage: c.avatarUrl != null
                            ? NetworkImage(c.avatarUrl!)
                            : null,
                        child: c.avatarUrl == null
                            ? Text(
                                (c.name ?? c.slug).characters.first
                                    .toUpperCase(),
                              )
                            : null,
                      ),
                      if (expanded) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.name ?? c.slug,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                c.live?.category ?? 'Live',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xffa9adb5),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.circle, size: 8, color: _green),
                        if (c.live?.viewerCount case final n?) ...[
                          const SizedBox(width: 6),
                          Text(
                            _viewers(n),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ],
                    ],
                  ),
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

/// Viewer count and category for a live channel, polled while something
/// watches it. autoDispose stops the loop when the channel view goes away;
/// a failed poll keeps the last value rather than blanking the count.
final _kickLiveProvider = StreamProvider.autoDispose
    .family<KickChannelStatus, String>((ref, slug) async* {
      final api = ref.watch(kickApiProvider);
      while (true) {
        try {
          yield await api.channelStatus(slug);
        } catch (_) {}
        await Future<void>.delayed(const Duration(seconds: 20));
      }
    });

String _grouped(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// The row under the video, laid out like kick.com's own: avatar, name, title
/// and category on the left; bell, follow, gift and subscribe on the right
/// with the viewer count beneath.
class _ChannelHeader extends ConsumerWidget {
  const _ChannelHeader({required this.tabId, required this.channel});

  final int tabId;
  final String channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final video = ref.watch(playbackProvider(tabId).select((s) => s.video));
    if (video == null) return const SizedBox.shrink();
    final status = ref.watch(_kickLiveProvider(channel)).value;
    final live = status?.live;
    final name = (video.uploader?.isNotEmpty ?? false)
        ? video.uploader!
        : video.id;
    final title = live?.title?.trim().isNotEmpty == true
        ? live!.title!.trim()
        : video.title;
    final followed = ref.watch(
      preferencesProvider.select(
        (p) => p.kickFollows.any((f) => f.slug == channel.toLowerCase()),
      ),
    );
    void openOnKick() => unawaited(
      ref
          .read(managedBrowserServiceProvider)
          .openUrl('https://kick.com/$channel'),
    );
    Widget square(String tip, Widget icon, VoidCallback onTap) => Tooltip(
      message: tip,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: _surface,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
        ),
        onPressed: onTap,
        child: icon,
      ),
    );

    final avatar = Stack(
      clipBehavior: Clip.none,
      children: [
        DecoratedBox(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: _green,
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: CircleAvatar(
              radius: 30,
              backgroundColor: _surface,
              foregroundImage: video.avatarUrl == null
                  ? null
                  : ResizeImage(
                      NetworkImage(video.avatarUrl!),
                      width: (60 * MediaQuery.devicePixelRatioOf(context))
                          .ceil(),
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
                color: _green,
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
                        child: Icon(Icons.verified, size: 20, color: _green),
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
                            color: _green,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      for (final tag in [?live.language, ...live.tags])
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: _surface,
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
            square(
              'Notifications (on kick.com)',
              const Icon(Icons.notifications_none),
              openOnKick,
            ),
            const SizedBox(width: 8),
            square(
              followed ? 'Unfollow channel' : 'Follow channel',
              Icon(
                followed ? Icons.favorite : Icons.favorite_border,
                color: followed ? _green : null,
              ),
              () => ref
                  .read(preferencesProvider.notifier)
                  .toggleKickFollow(KickFollow(slug: channel, name: channel)),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _surface,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
              ),
              onPressed: openOnKick,
              icon: const Icon(Icons.card_giftcard),
              label: const Text('Gift Subs'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: Colors.black,
                minimumSize: const Size(0, 48),
              ),
              onPressed: openOnKick,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: const Text('Subscribe'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.groups, size: 18, color: _green),
            const SizedBox(width: 6),
            Text(
              live?.viewerCount == null ? '—' : _grouped(live!.viewerCount!),
              style: const TextStyle(
                color: _green,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Text(' watching'),
            const SizedBox(width: 16),
            IconButton(
              tooltip: 'Copy channel link',
              icon: const Icon(Icons.share_outlined, size: 20),
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: 'https://kick.com/$channel'),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Channel link copied')),
                  );
                }
              },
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
