import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/kick/kick_sidebar.dart';
import '../account/account_providers.dart';

/// The shared rail fed from the browser's sources: the follows of a
/// session-token sign-in and kick.com's recommendations (the featured channels when signed out).
class WebSidebar extends ConsumerWidget {
  const WebSidebar({this.currentSlug, super.key});

  final String? currentSlug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final followed = ref.watch(followedProvider);
    final signedIn = ref.watch(accountProvider).value?.signedIn ?? false;
    return KickSidebar(
      expanded: true,
      currentSlug: currentSlug,
      followed: followed.value ?? const [],
      loadingFollowed: followed.isLoading,
      followedHeading: 'FOLLOWED CHANNELS',
      emptyFollowedLabel: signedIn
          ? 'No followed channels'
          : 'Sign in to see follows',
      recommended: [
        for (final c in ref.watch(recommendedProvider).value ?? const [])
          if (c.isLive) c,
      ],
      onHome: () =>
          Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false),
      onSelect: (slug) => Navigator.pushNamed(context, '/$slug'),
    );
  }
}
