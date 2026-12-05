import '../../domain/models/video_comment.dart';
import '../services/yt_dlp_service.dart';

/// Raised when a video's comments cannot be shown for a reason the viewer
/// should simply be told, rather than treated as a failure.
final class CommentsUnavailableException implements Exception {
  const CommentsUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Top-level comments on a video, read through yt-dlp.
///
/// yt-dlp has no page token, so a page is "the first N comments" with N
/// growing; each page costs a full run (~2 s), and only what is new is
/// returned so the controller can keep appending.
final class CommentsRepository {
  CommentsRepository({required YtDlpService ytDlp}) : _ytDlp = ytDlp;

  static const _pageSize = 20;

  /// shortcut: each "Show more" re-runs yt-dlp for a longer prefix, so the cost
  /// grows with depth. Past this the button goes away; raise it, or cache the
  /// fetched prefix, if viewers reach the end.
  static const _maxComments = 200;

  final YtDlpService _ytDlp;

  /// [pageToken] is the number of comments the next page should reach.
  Future<CommentPage> load(String videoId, {String? pageToken}) async {
    final upTo = int.tryParse(pageToken ?? '') ?? _pageSize;
    final all = await _ytDlp.comments(videoId, count: upTo);
    if (all.isEmpty && upTo == _pageSize) {
      // yt-dlp reports a video with comments turned off and one nobody has
      // commented on identically, so the message has to cover both.
      throw const CommentsUnavailableException(
        'This video has no comments, or they are turned off.',
      );
    }
    return CommentPage(
      comments: all.skip(upTo - _pageSize).toList(),
      nextPageToken: all.length >= upTo && upTo < _maxComments
          ? '${upTo + _pageSize}'
          : null,
    );
  }
}
