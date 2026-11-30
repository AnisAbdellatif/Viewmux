import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/kick_follow.dart';
import '../controllers/add_follow_controller.dart';
import '../controllers/followed_channels_controller.dart';
import '../controllers/kick_follows_controller.dart';

/// "Following on Kick", on Home: live channels as cards, the rest compact.
///
/// Watching [followedChannelsProvider] is what makes it poll, and this is
/// the only thing that should — see `FollowedChannelsController`.
class FollowingSection extends ConsumerWidget {
  const FollowingSection({required this.onOpen, super.key});

  final ValueChanged<FollowedChannel> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final followed = ref.watch(followedChannelsProvider);
    final controller = ref.read(followedChannelsProvider.notifier);
    final live = followed.live.toList();
    final notLive = followed.notLive.toList();
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 40,
          child: Row(
            children: [
              Text('Following on Kick', style: theme.textTheme.titleMedium),
              const Spacer(),
              if (followed.refreshing)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              if (followed.channels.isNotEmpty)
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: () => controller.refresh(force: true),
                  icon: const Icon(Icons.refresh, size: 20),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const _FollowField(),
        const SizedBox(height: 12),
        if (followed.channels.isEmpty)
          Text(
            'Nothing followed yet. Type a channel above, or press Follow '
            'beside a Kick channel\'s name over the video; its live status '
            'shows up here. Follows are kept on this computer — no Kick '
            'account involved.',
            style: muted,
          )
        else ...[
          if (followed.unreachable) ...[
            Text(
              'Could not reach Kick, so whether these channels are live is '
              'unknown. It will try again in a minute.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 12),
          ],
          for (final channel in live)
            _LiveRow(
              channel: channel,
              onOpen: () => onOpen(channel),
              onUnfollow: () => _unfollow(ref, channel),
            ),
          if (live.isEmpty && !followed.refreshing && !followed.unreachable)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('No one you follow is live right now.', style: muted),
            ),
          if (notLive.isNotEmpty) ...[
            if (live.isNotEmpty) const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final channel in notLive)
                  _OfflineChip(
                    channel: channel,
                    onOpen: () => onOpen(channel),
                    onUnfollow: () => _unfollow(ref, channel),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  void _unfollow(WidgetRef ref, FollowedChannel channel) =>
      ref.read(kickFollowsProvider.notifier).unfollow(channel.slug);
}

/// Follow by name or link. The field and its focus are view-local; checking
/// the name with Kick and adding it is [AddFollowController]'s.
class _FollowField extends ConsumerStatefulWidget {
  const _FollowField();

  @override
  ConsumerState<_FollowField> createState() => _FollowFieldState();
}

class _FollowFieldState extends ConsumerState<_FollowField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final input = _controller.text;
    if (input.trim().isEmpty) return;
    final followed = await ref.read(addFollowProvider.notifier).submit(input);
    // Cleared only if the field still holds what was submitted: the viewer
    // may have started typing the next name while Kick was answering.
    if (followed && mounted && _controller.text == input) _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final adding = ref.watch(addFollowProvider);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: TextField(
        controller: _controller,
        enabled: !adding.isLoading,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          hintText: 'Follow a channel: name or kick.com link',
          prefixIcon: const Icon(Icons.favorite_border, size: 20),
          border: const OutlineInputBorder(),
          isDense: true,
          errorText: adding.hasError && !adding.isLoading
              ? adding.error.toString()
              : null,
          errorMaxLines: 2,
          suffixIcon: adding.isLoading
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  tooltip: 'Follow',
                  onPressed: _submit,
                  icon: Icon(Icons.add, color: theme.colorScheme.primary),
                ),
        ),
      ),
    );
  }
}

/// A live channel: the stream's picture, its title, and who, how many and
/// how long.
class _LiveRow extends StatelessWidget {
  const _LiveRow({
    required this.channel,
    required this.onOpen,
    required this.onUnfollow,
  });

  final FollowedChannel channel;
  final VoidCallback onOpen;
  final VoidCallback onUnfollow;

  static const _thumbWidth = 176.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final live = channel.live!;
    final meta = [
      if (live.viewersLabel.isNotEmpty) live.viewersLabel,
      ?live.category,
      if (live.uptimeLabel(DateTime.now()) case final up when up.isNotEmpty)
        'live for $up',
    ].join(' · ');
    // Decoded at the size drawn. Kick's thumbnails are full frames, and a
    // list of them decoded whole would hold megabytes each in the image
    // cache for a 176 px picture.
    final decodeWidth = (_thumbWidth * MediaQuery.devicePixelRatioOf(context))
        .ceil();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _ChannelActions(
        onOpen: onOpen,
        onUnfollow: onUnfollow,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: _thumbWidth,
                  height: _thumbWidth * 9 / 16,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: switch (live.thumbnailUrl) {
                          final url? => Image.network(
                            url,
                            fit: BoxFit.cover,
                            cacheWidth: decodeWidth,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.live_tv_outlined),
                          ),
                          _ => const Icon(Icons.live_tv_outlined),
                        },
                      ),
                      const Positioned(left: 6, top: 6, child: _LiveBadge()),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(
                      live.title ?? '${channel.name} on Kick',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _ChannelAvatar(channel: channel, radius: 9),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            channel.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              _UnfollowMenu(onUnfollow: onUnfollow),
            ],
          ),
        ),
      ),
    );
  }
}

/// A channel that is not live, or whose status is not known: a name, and
/// a word on which.
class _OfflineChip extends StatelessWidget {
  const _OfflineChip({
    required this.channel,
    required this.onOpen,
    required this.onUnfollow,
  });

  final FollowedChannel channel;
  final VoidCallback onOpen;
  final VoidCallback onUnfollow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (note, detail) = switch (channel) {
      FollowedChannel(isChecking: true) => ('Checking…', null),
      FollowedChannel(:final error?) => ('Status unknown', error),
      _ => ('Offline', null),
    };

    final chip = SizedBox(
      width: 220,
      child: _ChannelActions(
        onOpen: onOpen,
        onUnfollow: onUnfollow,
        borderRadius: BorderRadius.circular(8),
        child: Ink(
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 0, 6),
            child: Row(
              children: [
                _ChannelAvatar(channel: channel, radius: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(
                        note,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                _UnfollowMenu(onUnfollow: onUnfollow),
              ],
            ),
          ),
        ),
      ),
    );
    return detail == null ? chip : Tooltip(message: detail, child: chip);
  }
}

/// Click opens, right-click offers the same choices as the trailing menu.
class _ChannelActions extends StatelessWidget {
  const _ChannelActions({
    required this.onOpen,
    required this.onUnfollow,
    required this.borderRadius,
    required this.child,
  });

  final VoidCallback onOpen;
  final VoidCallback onUnfollow;
  final BorderRadius borderRadius;
  final Widget child;

  Future<void> _showMenu(BuildContext context, Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final chose = await showMenu<_Action>(
      context: context,
      position: RelativeRect.fromRect(
        position & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(value: _Action.open, child: Text('Open')),
        PopupMenuItem(value: _Action.unfollow, child: Text('Unfollow')),
      ],
    );
    switch (chose) {
      case _Action.open:
        onOpen();
      case _Action.unfollow:
        onUnfollow();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onOpen,
      onSecondaryTapUp: (details) => _showMenu(context, details.globalPosition),
      borderRadius: borderRadius,
      child: child,
    ),
  );
}

enum _Action { open, unfollow }

class _UnfollowMenu extends StatelessWidget {
  const _UnfollowMenu({required this.onUnfollow});

  final VoidCallback onUnfollow;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_Action>(
    tooltip: 'More',
    iconSize: 18,
    icon: const Icon(Icons.more_vert),
    onSelected: (_) => onUnfollow(),
    itemBuilder: (_) => const [
      PopupMenuItem(value: _Action.unfollow, child: Text('Unfollow')),
    ],
  );
}

/// The channel's picture, or its initial until — or unless — one arrives.
class _ChannelAvatar extends StatelessWidget {
  const _ChannelAvatar({required this.channel, required this.radius});

  final FollowedChannel channel;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final initial = channel.name.trim();
    // Kick's `profile_pic` is the full-size upload; decoded whole it would
    // cost megabytes of image cache per channel for a 28 px circle.
    final decodeWidth = (radius * 2 * MediaQuery.devicePixelRatioOf(context))
        .ceil();
    return CircleAvatar(
      radius: radius,
      foregroundImage: switch (channel.avatarUrl) {
        final url? => ResizeImage(NetworkImage(url), width: decodeWidth),
        _ => null,
      },
      child: Text(
        initial.isEmpty ? '?' : initial.characters.first.toUpperCase(),
        style: TextStyle(fontSize: radius * 0.9, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      // Kick's green rather than YouTube's red: this list is Kick's.
      color: const Color(0xFF53FC18),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      child: Text(
        'LIVE',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Colors.black,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    ),
  );
}
