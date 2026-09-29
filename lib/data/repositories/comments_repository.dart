import '../../domain/models/video_comment.dart';
import '../services/youtube_api_client.dart';
import 'auth_repository.dart';

/// Raised when a video's comments cannot be shown for a reason the viewer
/// should simply be told, rather than treated as a failure.
final class CommentsUnavailableException implements Exception {
  const CommentsUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Top-level comments on a video.
///
/// One unit of quota per page, so unlike search this can be paged freely —
/// the limit is the viewer's patience, not the budget.
final class CommentsRepository {
  CommentsRepository({
    required AuthRepository auth,
    required YoutubeApiClient api,
  }) : _auth = auth,
       _api = api;

  static const _pageSize = 20;

  final AuthRepository _auth;
  final YoutubeApiClient _api;

  Future<CommentPage> load(String videoId, {String? pageToken}) async {
    final Map<String, Object?> json;
    try {
      json = await _api.get(
        'commentThreads',
        session: await _auth.authorize(),
        parameters: {
          'part': 'snippet',
          'videoId': videoId,
          'maxResults': '$_pageSize',
          'order': 'relevance',
          // Null-aware map entry: dropped entirely on the first page.
          'pageToken': ?pageToken,
        },
      );
    } on YoutubeApiException catch (error) {
      // A creator turning comments off is the single most common outcome here
      // and is not an error worth an alarming message.
      if (error.message.toLowerCase().contains('disabled')) {
        throw const CommentsUnavailableException(
          'Comments are turned off for this video.',
        );
      }
      rethrow;
    }

    return CommentPage(
      comments: [
        for (final item
            in (json['items'] as List<Object?>? ?? const [])
                .cast<Map<String, Object?>>())
          ?_commentFrom(item),
      ],
      nextPageToken: json['nextPageToken'] as String?,
    );
  }

  VideoComment? _commentFrom(Map<String, Object?> item) {
    final thread = item['snippet'] as Map<String, Object?>?;
    final top = thread?['topLevelComment'] as Map<String, Object?>?;
    final snippet = top?['snippet'] as Map<String, Object?>?;
    if (snippet == null) return null;

    return VideoComment(
      id: top?['id'] as String? ?? item['id'] as String? ?? '',
      author: snippet['authorDisplayName'] as String? ?? 'Someone',
      // textOriginal rather than textDisplay: the latter is HTML, and this is
      // rendered as plain text.
      text: snippet['textOriginal'] as String? ?? '',
      publishedAt:
          DateTime.tryParse(snippet['publishedAt'] as String? ?? '') ??
          DateTime.now(),
      authorAvatarUrl: snippet['authorProfileImageUrl'] as String?,
      likeCount: (snippet['likeCount'] as num?)?.toInt() ?? 0,
      replyCount: (thread?['totalReplyCount'] as num?)?.toInt() ?? 0,
    );
  }
}
