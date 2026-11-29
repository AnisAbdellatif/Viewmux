import '../../domain/models/kick_channel_about.dart';
import '../../domain/models/kick_emote.dart';
import '../../domain/models/kick_follow.dart';

/// Raised for anything the viewer should be told in words ("offline", "no such
/// channel"). Browser twin of the desktop `KickException`, which cannot be
/// imported here because its file pulls in kicksdk (dart:ffi / dart:io).
final class WebKickException implements Exception {
  const WebKickException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What the player needs for one live channel.
final class WebKickStream {
  const WebKickStream({
    required this.slug,
    required this.name,
    required this.title,
    required this.playbackUrl,
    this.bio,
    this.avatarUrl,
  });
  final String slug;
  final String name;
  final String title;

  /// The IVS *master* playlist (token included). The IVS player takes the
  /// master as is and does its own variant selection.
  final Uri playbackUrl;
  final String? bio;
  final String? avatarUrl;
}

/// Kick's unofficial web API, called straight from the browser: kick.com sends
/// permissive CORS for these GETs (verified with curl, any Origin is
/// reflected). Read-only; nothing here needs a session.
///
/// STUB: bodies are filled in by the data task.
final class WebKickApi {
  Future<KickChannelStatus> channelStatus(String slug) =>
      throw UnimplementedError();

  /// Throws [WebKickException] when the channel is offline or unknown.
  Future<WebKickStream> resolve(String slug) => throw UnimplementedError();

  /// kick.com's featured live channels (`/stream/featured-livestreams/<lang>`).
  Future<List<KickChannelStatus>> featured({String language = 'en'}) =>
      throw UnimplementedError();

  Future<KickChannelAbout> channelAbout(String slug) =>
      throw UnimplementedError();

  Future<List<KickEmoteSet>> emoteSets(String slug) =>
      throw UnimplementedError();
}
