/// A top-level comment on a video.
///
/// Replies are counted but not fetched: each thread's replies are another
/// request, and a comment section is read far more often than it is expanded.
final class VideoComment {
  const VideoComment({
    required this.id,
    required this.author,
    required this.text,
    required this.publishedAt,
    this.authorAvatarUrl,
    this.likeCount = 0,
    this.replyCount = 0,
  });

  final String id;
  final String author;
  final String text;
  final DateTime publishedAt;
  final String? authorAvatarUrl;
  final int likeCount;
  final int replyCount;

  String get likeLabel => switch (likeCount) {
    0 => '',
    final count when count >= 1000000 =>
      '${(count / 1000000).toStringAsFixed(1)}M',
    final count when count >= 1000 => '${(count / 1000).toStringAsFixed(1)}K',
    final count => '$count',
  };

  String get publishedLabel {
    final age = DateTime.now().difference(publishedAt);
    return switch (age) {
      final a when a.inDays >= 365 => '${a.inDays ~/ 365}y ago',
      final a when a.inDays >= 30 => '${a.inDays ~/ 30}mo ago',
      final a when a.inDays >= 1 => '${a.inDays}d ago',
      final a when a.inHours >= 1 => '${a.inHours}h ago',
      final a when a.inMinutes >= 1 => '${a.inMinutes}m ago',
      _ => 'just now',
    };
  }
}

/// One page of comments, plus the token for the next.
final class CommentPage {
  const CommentPage({required this.comments, this.nextPageToken});

  final List<VideoComment> comments;
  final String? nextPageToken;

  bool get hasMore => nextPageToken != null;
}
