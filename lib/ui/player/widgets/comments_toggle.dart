import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../comments/controllers/comments_panel_controller.dart';

/// Opens and closes the column beside the video — comments on YouTube, live
/// chat on Kick — from the top-right of the picture.
///
/// Styled as a floating pill rather than as part of the transport bar: it
/// changes the shape of the page rather than the state of playback, and the
/// bar along the bottom is entirely about the latter.
class CommentsToggle extends ConsumerWidget {
  const CommentsToggle({required this.tabId, required this.label, super.key});

  final int tabId;

  /// `Comments` or `Chat`, for what the column holds on this site.
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(commentsPanelProvider(tabId));
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: ref.read(commentsPanelProvider(tabId).notifier).toggle,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 7, 13, 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  open
                      ? Icons.chat_bubble
                      : Icons.chat_bubble_outline,
                  size: 15,
                  color: Colors.white,
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
