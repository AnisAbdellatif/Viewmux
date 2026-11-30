import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'kick_data.dart';
import 'kick_theme.dart';

/// The row under the video, laid out like kick.com's own: avatar, name, title
/// and category on the left; [actions] on the right with the viewer count and
/// a share button beneath. The platform decides what the actions are.
class KickChannelHeader extends ConsumerWidget {
  const KickChannelHeader({
    required this.slug,
    required this.name,
    required this.title,
    required this.actions,
    this.avatarUrl,
    super.key,
  });

  final String slug;
  final String name;
  final String title;
  final String? avatarUrl;
  final Widget actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(kickLiveStatusProvider(slug)).value;
    final live = status?.live;
    final shownTitle = live?.title?.trim().isNotEmpty == true
        ? live!.title!.trim()
        : title;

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
              foregroundImage: avatarUrl == null
                  ? null
                  : ResizeImage(
                      NetworkImage(avatarUrl!),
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
              Text(shownTitle, maxLines: 2, overflow: TextOverflow.ellipsis),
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
        actions,
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.groups, size: 18, color: kickGreen),
            const SizedBox(width: 6),
            Text(
              live?.viewerCount == null
                  ? '—'
                  : groupedCount(live!.viewerCount!),
              style: const TextStyle(
                color: kickGreen,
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
                  ClipboardData(text: 'https://kick.com/$slug'),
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
