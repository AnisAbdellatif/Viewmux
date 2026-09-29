/// Where a tab currently is.
///
/// Sealed so the view switch is exhaustive: adding a route without handling it
/// becomes a compile error rather than a blank pane.
sealed class TabRoute {
  const TabRoute();
}

/// The subscription feed.
final class HomeRoute extends TabRoute {
  const HomeRoute();

  @override
  bool operator ==(Object other) => other is HomeRoute;

  @override
  int get hashCode => (HomeRoute).hashCode;
}

/// Results for a query.
final class SearchRoute extends TabRoute {
  const SearchRoute(this.query);

  final String query;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SearchRoute && query == other.query;

  @override
  int get hashCode => Object.hash(SearchRoute, query);
}

/// A video playing in this tab.
final class WatchRoute extends TabRoute {
  const WatchRoute({required this.videoId, this.title});

  final String videoId;

  /// Known ahead of playback when the viewer came from the feed, so the tab
  /// can be labelled before the stream has even resolved.
  final String? title;

  String get watchUrl => 'https://www.youtube.com/watch?v=$videoId';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WatchRoute && videoId == other.videoId;

  @override
  int get hashCode => Object.hash(WatchRoute, videoId);
}
