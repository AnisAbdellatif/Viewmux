import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/comments_controller.dart';
import '../controllers/comments_panel_controller.dart';
import 'comments_section.dart';

/// The comments column beside the video.
///
/// Its own scroll view, unlike the slivers this used to contribute to the
/// watch page's single scroll — side by side there is no shared scroll to
/// join, and nothing nested to fight over the wheel.
///
/// Give it a `ValueKey(videoId)` so opening another video in the same tab
/// remounts it rather than leaving the previous video's comments on screen.
class CommentsPanel extends ConsumerStatefulWidget {
  const CommentsPanel({required this.videoId, required this.tabId, super.key});

  final String videoId;
  final int tabId;

  @override
  ConsumerState<CommentsPanel> createState() => _CommentsPanelState();
}

class _CommentsPanelState extends ConsumerState<CommentsPanel> {
  @override
  void initState() {
    super.initState();
    // Opening the column *is* the request, so it loads on arrival. Asking
    // again with a button inside it would be asking twice for the same thing.
    //
    // After the frame rather than during it: `load` moves the provider to
    // its loading state, and doing that while this widget is still building
    // is a rebuild inside a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(commentsProvider(widget.videoId).notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('Comments', style: theme.textTheme.titleSmall),
                ),
                IconButton(
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Hide comments',
                  icon: const Icon(Icons.close),
                  onPressed: ref
                      .read(commentsPanelProvider(widget.tabId).notifier)
                      .close,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: CustomScrollView(
              slivers: [CommentsSection(videoId: widget.videoId)],
            ),
          ),
        ],
      ),
    );
  }
}
