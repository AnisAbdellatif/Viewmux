/// Recognising YouTube links, in one place.
///
/// Both the stream resolver and the search field need to answer "is this a
/// link or something the viewer typed?", and two answers that disagree would
/// mean a pasted URL searched for itself.
abstract final class YoutubeLink {
  static const _hosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
    'youtu.be',
  };

  static final _bareId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  /// The video id in [input], or null if it does not name one.
  ///
  /// Accepts a watch URL, a youtu.be or /shorts/ or /embed/ link, and a bare
  /// eleven-character id.
  static String? videoIdOf(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    if (_bareId.hasMatch(trimmed)) return trimmed;

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || !_hosts.contains(uri.host)) {
      return null;
    }
    if (uri.host == 'youtu.be') {
      return _validId(uri.pathSegments.firstOrNull);
    }
    if (uri.queryParameters['v'] case final id?) return _validId(id);
    // /shorts/<id>, /embed/<id>, /live/<id>
    if (uri.pathSegments.length >= 2) {
      const carriers = {'shorts', 'embed', 'live', 'v'};
      if (carriers.contains(uri.pathSegments.first)) {
        return _validId(uri.pathSegments[1]);
      }
    }
    return null;
  }

  /// Whether [input] should be opened rather than searched for.
  static bool isVideoLink(String input) => videoIdOf(input) != null;

  static String watchUrl(String videoId) =>
      'https://www.youtube.com/watch?v=$videoId';

  static String? _validId(String? candidate) =>
      candidate != null && _bareId.hasMatch(candidate) ? candidate : null;
}
