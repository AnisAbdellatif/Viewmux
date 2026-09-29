import 'media_track.dart';

/// A YouTube video resolved to stream URLs that a player can open directly.
///
/// Every selectable quality and audio track is resolved in one yt-dlp call, so
/// switching either during playback is instant and does not re-shell out.
final class ResolvedVideo {
  const ResolvedVideo({
    required this.id,
    required this.title,
    required this.videoTracks,
    required this.resolvedAt,
    this.audioTracks = const [],
    this.uploader,
    this.channelId,
    this.duration,
    this.isLive = false,
  });

  final String id;
  final String title;

  /// The channel's display name, as yt-dlp reports it.
  final String? uploader;

  /// The channel's id, which yt-dlp gives but its picture is not — that needs
  /// `channels.list`. See `ChannelRepository`.
  final String? channelId;

  /// Absent for a live stream, which has no length to report yet.
  final Duration? duration;

  /// A broadcast still in progress. It has no end to scrub towards, and
  /// YouTube publishes it only as HLS.
  final bool isLive;

  /// Selectable video streams, best first.
  final List<VideoTrack> videoTracks;

  /// Selectable audio streams, the original first and dubs after. Empty when
  /// the only formats available already carry sound.
  final List<AudioTrack> audioTracks;

  /// googlevideo URLs are signed and expire after a few hours; the app
  /// re-resolves rather than replaying a stale link.
  final DateTime resolvedAt;

  /// The page this was resolved from, for showing in the URL field the way a
  /// browser's address bar shows the current page.
  String get watchUrl => 'https://www.youtube.com/watch?v=$id';

  /// Highest resolution available, which is what playback starts on.
  VideoTrack get defaultTrack => videoTracks.first;

  /// True when this video was published with dubs, so the UI knows whether an
  /// audio picker is worth showing at all.
  bool get hasAlternateAudio => audioTracks.length > 1;

  /// The best track no taller than [maxHeight], or the best overall when that
  /// is null. [videoTracks] is sorted best first, so the first match is the
  /// highest that fits; if every stream exceeds the cap the smallest is used,
  /// since refusing to play would be a worse answer than playing it large.
  VideoTrack trackWithin(int? maxHeight) {
    if (maxHeight == null) return defaultTrack;
    return videoTracks.firstWhere(
      (track) => (track.height ?? 0) <= maxHeight,
      orElse: () => videoTracks.last,
    );
  }

  /// The audio to play, honouring a language preference.
  ///
  /// [language] null means "whatever the video was made in" — the important
  /// default, because YouTube's dubs are not obviously dubs until you hear
  /// them. A requested language that this video does not offer falls back to
  /// the original rather than to an arbitrary third language.
  AudioTrack? audioFor(VideoTrack track, {String? language}) {
    if (track.hasAudio || audioTracks.isEmpty) return null;
    if (language != null) {
      for (final audio in audioTracks) {
        if (audio.matchesLanguage(language)) return audio;
      }
    }
    return originalAudio;
  }

  /// The track the video was published with, or the best guess when nothing is
  /// marked — a single unlabelled track is by definition the original.
  AudioTrack? get originalAudio {
    if (audioTracks.isEmpty) return null;
    for (final audio in audioTracks) {
      if (audio.isOriginal) return audio;
    }
    for (final audio in audioTracks) {
      if (audio.language == null) return audio;
    }
    return audioTracks.first;
  }
}
