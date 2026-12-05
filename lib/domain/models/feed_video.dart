import 'media_ref.dart';

/// A video as it appears in a list — the feed now, search results later.
final class FeedVideo {
  const FeedVideo({
    required this.id,
    required this.title,
    required this.channelId,
    required this.channelTitle,
    this.publishedAt,
    this.thumbnailUrl,
    this.duration,
    this.viewCount,
    this.likeCount,
    this.dislikeCount,
    this.isLive = false,
  });

  factory FeedVideo.fromJson(Map<String, Object?> json) => FeedVideo(
    id: json['id']! as String,
    title: json['title']! as String,
    channelId: json['channelId']! as String,
    channelTitle: json['channelTitle']! as String,
    publishedAt: switch (json['publishedAt']) {
      final String at => DateTime.tryParse(at),
      _ => null,
    },
    thumbnailUrl: json['thumbnailUrl'] as String?,
    duration: switch (json['durationMs']) {
      final int ms => Duration(milliseconds: ms),
      _ => null,
    },
    viewCount: (json['viewCount'] as num?)?.toInt(),
    likeCount: (json['likeCount'] as num?)?.toInt(),
    dislikeCount: (json['dislikeCount'] as num?)?.toInt(),
    isLive: json['isLive'] as bool? ?? false,
  );

  final String id;
  final String title;
  final String channelId;
  final String channelTitle;

  /// When it went up, where that is known.
  ///
  /// yt-dlp's search returns no date at all in flat mode — `timestamp`
  /// and `upload_date` are both null — so this is absent rather than
  /// guessed. Showing "just now" against a ten-year-old video would be
  /// worse than showing nothing.
  final DateTime? publishedAt;
  final String? thumbnailUrl;

  /// Filled in by the enrichment pass; absent until then, and for live videos.
  final Duration? duration;
  final int? viewCount;

  /// Only from [withDetails]: a list never carries it.
  final int? likeCount;

  /// An estimate from Return YouTube Dislike: YouTube stopped publishing the
  /// real count in 2021. Absent when that service has no answer.
  final int? dislikeCount;

  /// A broadcast in progress. Also from the enrichment pass, which is the
  /// only call that asks YouTube about the video itself rather than about the
  /// list it came from.
  final bool isLive;

  /// Search runs through yt-dlp's YouTube search, so every result is one.
  MediaRef get ref => MediaRef.youtube(id);

  String get watchUrl => ref.pageUrl;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'channelId': channelId,
    'channelTitle': channelTitle,
    'publishedAt': publishedAt?.toIso8601String(),
    'thumbnailUrl': thumbnailUrl,
    'durationMs': duration?.inMilliseconds,
    'viewCount': viewCount,
    'likeCount': likeCount,
    'dislikeCount': dislikeCount,
    'isLive': isLive,
  };

  /// This video with what its own page says, which the list it came from
  /// leaves out (the date and likes) or gets less exactly (the views).
  FeedVideo withDetails(VideoDetails details) => FeedVideo(
    id: id,
    title: title,
    channelId: channelId,
    channelTitle: channelTitle,
    publishedAt: details.publishedAt ?? publishedAt,
    thumbnailUrl: thumbnailUrl,
    duration: duration,
    viewCount: details.viewCount ?? viewCount,
    likeCount: details.likeCount ?? likeCount,
    dislikeCount: details.dislikeCount ?? dislikeCount,
    isLive: isLive,
  );

  /// `4:07`, or `1:02:33` past an hour.
  String get durationLabel {
    final value = duration;
    if (value == null) return '';
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds'
        : '$minutes:$seconds';
  }

  /// `1.2M views`, the way a viewer reads counts rather than as digits.
  String get viewCountLabel => switch (viewCount) {
    null => '',
    final count => '${compactCount(count)} views',
  };

  String get dislikeCountLabel => switch (dislikeCount) {
    null => '',
    final count => '${compactCount(count)} dislikes',
  };

  String get likeCountLabel => switch (likeCount) {
    null => '',
    final count => '${compactCount(count)} likes',
  };

  String get publishedLabel {
    if (isLive) return 'Streaming now';
    final at = publishedAt;
    if (at == null) return '';
    final age = DateTime.now().difference(at);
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

/// What a video's own page adds to its card; every part may be missing.
typedef VideoDetails = ({
  DateTime? publishedAt,
  int? viewCount,
  int? likeCount,
  int? dislikeCount,
});

/// `1.2M`, `34K`, `512`.
String compactCount(int count) => switch (count) {
  >= 1000000 =>
    '${(count / 1000000).toStringAsFixed(count >= 10000000 ? 0 : 1)}M',
  >= 1000 => '${(count / 1000).toStringAsFixed(count >= 10000 ? 0 : 1)}K',
  _ => '$count',
};
