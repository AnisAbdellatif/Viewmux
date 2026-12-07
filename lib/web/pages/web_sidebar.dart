import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:web/web.dart' as web;

import '../../ui/kick/kick_sidebar.dart';
import '../account/account_providers.dart';

/// The viewer's choice for the rail (null: follow the window width).
final class NavExpanded extends Notifier<bool?> {
  @override
  bool? build() => null;
  void set(bool v) => state = v;
}

final navExpandedProvider = NotifierProvider<NavExpanded, bool?>(
  NavExpanded.new,
);

/// Same default as the desktop: labels from 1280 px.
bool navExpandedFor(WidgetRef ref, double width) =>
    ref.watch(navExpandedProvider) ?? width >= 1280;

/// The shared rail fed from the browser's sources: the follows of a
/// session-token sign-in and kick.com's recommendations (the featured channels when signed out).
class WebSidebar extends ConsumerWidget {
  const WebSidebar({this.currentSlug, this.onSelect, super.key});

  final String? currentSlug;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final followed = ref.watch(followedProvider);
    final recommended = ref.watch(recommendedProvider);
    final signedIn = ref.watch(accountProvider).value?.signedIn ?? false;
    return KickSidebar(
      expanded: navExpandedFor(ref, MediaQuery.sizeOf(context).width),
      currentSlug: currentSlug,
      followed: followed.value ?? const [],
      loadingFollowed: followed.isLoading,
      refreshing: followed.isLoading || recommended.isLoading,
      followedHeading: 'FOLLOWED CHANNELS',
      emptyFollowedLabel: signedIn
          ? 'No followed channels'
          : 'Sign in to see follows',
      recommended: [
        for (final c in recommended.value ?? const [])
          if (c.isLive) c,
      ],
      onHome: () =>
          Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false),
      onRefresh: () {
        ref.invalidate(followedProvider);
        ref.invalidate(recommendedProvider);
      },
      onOpenInNewTab: (slug) => web.window.open('/$slug', '_blank'),
      onSelect: onSelect ?? ((slug) => Navigator.pushNamed(context, '/$slug')),
    );
  }
}
