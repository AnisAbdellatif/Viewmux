import 'media_ref.dart';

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

/// The landing page for a specific provider.
final class ProviderHomeRoute extends TabRoute {
  const ProviderHomeRoute(this.site);
  final MediaSite site;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProviderHomeRoute && site == other.site;

  @override
  int get hashCode => Object.hash(ProviderHomeRoute, site);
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

/// A video or broadcast playing in this tab.
final class WatchRoute extends TabRoute {
  const WatchRoute({required this.media, this.title});

  final MediaRef media;

  /// Known ahead of playback when the viewer came from the feed, so the tab
  /// can be labelled before the stream has even resolved.
  final String? title;

  String get watchUrl => media.pageUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is WatchRoute && media == other.media;

  @override
  int get hashCode => Object.hash(WatchRoute, media);
}

/// A Kick channel that is not live: its page without a player. A live one is
/// a [WatchRoute]; resolving an offline one lands here instead of failing.
final class KickChannelRoute extends TabRoute {
  const KickChannelRoute(this.slug);
  final String slug;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickChannelRoute && slug == other.slug;
  @override
  int get hashCode => Object.hash(KickChannelRoute, slug);
}

