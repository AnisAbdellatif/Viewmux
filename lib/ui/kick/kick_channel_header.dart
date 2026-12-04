import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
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
    this.live = true,
    this.subtitle,
    super.key,
  });

  final String slug;
  final String name;
  final String title;
  final String? avatarUrl;

  /// Laid out by the header, which wraps them; keep each one a single widget.
  final List<Widget> actions;

  /// False on an offline channel or a past broadcast: no LIVE badge, no viewer
  /// count, and [title] is not replaced by the live title.
  final bool live;

  /// A muted line under the title (`Offline`, `Past broadcast`).
  final String? subtitle;

  /// Content width from which the actions sit beside the text rather than
  /// under it; below it the header is a single column.
  static const wideFrom = 720.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(kickLiveStatusProvider(slug)).value;
    final session = live ? status?.live : null;
    final shownTitle = (live && session?.title?.trim().isNotEmpty == true)
        ? session!.title!.trim()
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
        if (live)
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        avatar,
        const SizedBox(width: 16),
        Flexible(
          // Name, title and game can be selected and copied.
          child: SelectionArea(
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
                    ),
                    if (status?.verified ?? false)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Tooltip(
                          message: 'Verified',
                          child: Icon(
                            Icons.verified,
                            size: 20,
                            color: kickGreen,
                          ),
                        ),
                      ),
                  ],
                ),
                if (shownTitle.isNotEmpty)
                  Text(
                    shownTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (subtitle case final s?)
                  Text(s, style: const TextStyle(color: kickMuted)),
                if (session?.category case final category?)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      category,
                      style: const TextStyle(
                        color: kickGreen,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    // On a row of its own under the whole header, small, so a channel with
    // many tags does not push the name and the actions apart.
    final tagList = [?session?.language, ...?session?.tags];
    final tags = tagList.isEmpty
        ? null
        : Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final tag in tagList)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: kickSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: Text(tag, style: const TextStyle(fontSize: 12)),
                  ),
                ),
            ],
          );

    // Built per layout below: wide puts the actions above the viewer line and
    // right-aligns both; narrow puts them under the text, left-aligned.
    Widget viewers(WrapAlignment alignment) => Wrap(
      alignment: alignment,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      children: [
        if (live)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.groups, size: 18, color: kickGreen),
              const SizedBox(width: 6),
              Text(
                session?.viewerCount == null
                    ? '—'
                    : groupedCount(session!.viewerCount!),
                style: const TextStyle(
                  color: kickGreen,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Text(' watching'),
            ],
          ),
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
    );

    Widget buttons(WrapAlignment alignment) => Wrap(
      alignment: alignment,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: actions,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
      // A fixed switch on the width actually available, not on what the
      // content happens to measure: the text is greedy (a long title takes any
      // width it is offered), so a content-driven Wrap dropped the actions
      // below the title long before the row was really full, and a fixed-width
      // action row overflowed once the column got narrow.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth < wideFrom) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    left,
                    const SizedBox(height: 12),
                    viewers(WrapAlignment.start),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      buttons(WrapAlignment.start),
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: left),
                  const SizedBox(width: 16),
                  // Never more than about half, so the name keeps room; the
                  // buttons wrap onto a second line inside this if they must.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(box.maxWidth * 0.55, 480),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (actions.isNotEmpty) buttons(WrapAlignment.end),
                        if (actions.isNotEmpty) const SizedBox(height: 12),
                        viewers(WrapAlignment.end),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          if (tags != null) ...[const SizedBox(height: 10), tags],
        ],
      ),
    );
  }
}
