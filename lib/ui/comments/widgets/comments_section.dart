import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/video_comment.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/comments_controller.dart';

/// Comments under the video, as slivers so they share the watch page's single
/// scroll rather than nesting one inside another.
///
/// Nothing is fetched until the viewer asks: a null page is the state before
/// the button has been pressed, not an empty comment section.
class CommentsSection extends ConsumerWidget {
  const CommentsSection({required this.videoId, super.key});

  final String videoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(isSignedInProvider)) {
      return const _Notice('Sign in to read comments.');
    }

    final comments = ref.watch(commentsProvider(videoId));
    final controller = ref.read(commentsProvider(videoId).notifier);

    return switch (comments) {
      // Not asked for yet. Checked before the other data cases, which would
      // otherwise match it too.
      AsyncData(value: null) => _ShowComments(onPressed: controller.load),
      AsyncError(:final error) => _Notice(
        '$error',
        onRetry: controller.canRetry ? controller.load : null,
      ),
      AsyncData(value: final page?) when page.comments.isEmpty => const _Notice(
        'No comments yet.',
      ),
      AsyncData(value: final page?) => _Loaded(videoId: videoId, page: page),
      _ => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
    };
  }
}

/// The whole comment section before it has been loaded.
class _ShowComments extends StatelessWidget {
  const _ShowComments({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.mode_comment_outlined, size: 18),
          label: const Text('Show comments'),
        ),
      ),
    ),
  );
}

class _Loaded extends ConsumerWidget {
  const _Loaded({required this.videoId, required this.page});

  final String videoId;
  final CommentPage page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(commentsProvider(videoId).notifier);

    return SliverList.list(
      children: [
        // No heading: CommentsPanel titles the column it lives in, and two
        // "Comments" one above the other read as a mistake.
        const SizedBox(height: 12),
        for (final comment in page.comments) _Comment(comment: comment),
        if (page.hasMore)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: controller.loadingMore ? null : controller.loadMore,
                icon: controller.loadingMore
                    ? const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.expand_more, size: 18),
                label: const Text('Show more comments'),
              ),
            ),
          )
        else
          const SizedBox(height: 24),
      ],
    );
  }
}

class _Comment extends StatelessWidget {
  const _Comment({required this.comment});

  final VideoComment comment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            foregroundImage: switch (comment.authorAvatarUrl) {
              final url? => NetworkImage(url),
              _ => null,
            },
            child: const Icon(Icons.person_outline, size: 16),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        comment.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      comment.publishedLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                // Selectable because a comment is the one thing on this page
                // people copy out of.
                SelectableText(
                  comment.text,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                ),
                if (comment.likeCount > 0 || comment.replyCount > 0) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      if (comment.likeCount > 0) ...[
                        Icon(
                          Icons.thumb_up_outlined,
                          size: 13,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          comment.likeLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 16),
                      ],
                      if (comment.replyCount > 0)
                        Text(
                          '${comment.replyCount} '
                          '${comment.replyCount == 1 ? 'reply' : 'replies'}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message, {this.onRetry});

  final String message;

  /// Present when the message is a failure the viewer can have another go at,
  /// rather than a fact about the video.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (onRetry case final retry?) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: retry,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
