import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../domain/models/kick_follow.dart';

/// The followed Kick channels, and following and unfollowing them.
///
/// The list itself lives in preferences; this is the one place that edits
/// it, so the rules — lower-cased slugs, no duplicates, the order they were
/// followed in — are kept in one place rather than by every button.
final class KickFollowsController extends Notifier<List<KickFollow>> {
  @override
  List<KickFollow> build() => ref.watch(
    preferencesProvider.select((preferences) => preferences.kickFollows),
  );

  bool isFollowing(String slug) {
    final key = slug.toLowerCase();
    return state.any((follow) => follow.slug == key);
  }

  /// Adds the channel at the end. Following one already followed keeps its
  /// place and takes the newer name and picture.
  void follow(String slug, {String? name, String? avatarUrl}) {
    if (slug.trim().isEmpty) return;
    final follow = KickFollow(
      slug: slug.trim(),
      name: name,
      avatarUrl: avatarUrl,
    );
    final index = state.indexWhere((f) => f.slug == follow.slug);
    _save(
      index < 0
          ? [...state, follow]
          : [
              for (final (i, existing) in state.indexed)
                i == index
                    ? existing.withDetails(name: name, avatarUrl: avatarUrl)
                    : existing,
            ],
    );
  }

  void unfollow(String slug) {
    final key = slug.toLowerCase();
    if (!isFollowing(key)) return;
    _save([
      for (final follow in state)
        if (follow.slug != key) follow,
    ]);
  }

  /// Keeps the stored name and picture in step with what Kick last said, so
  /// a renamed channel is drawn under its new name the next time the list
  /// opens, before the network has answered. Writes nothing when nothing
  /// changed — this runs after every poll.
  void remember(Iterable<KickChannelStatus> statuses) {
    final bySlug = {for (final status in statuses) status.slug: status};
    final updated = [
      for (final follow in state)
        switch (bySlug[follow.slug]) {
          final status? => follow.withDetails(
            name: status.name,
            avatarUrl: status.avatarUrl,
          ),
          _ => follow,
        },
    ];
    // KickFollow compares by value, so this is "did any name or picture
    // actually change", not "was anything reported".
    for (final (i, follow) in updated.indexed) {
      if (follow != state[i]) {
        _save(updated);
        return;
      }
    }
  }

  void _save(List<KickFollow> follows) {
    ref.read(preferencesProvider.notifier).setKickFollows(follows);
    state = ref.read(preferencesProvider).kickFollows;
  }
}

final kickFollowsProvider =
    NotifierProvider<KickFollowsController, List<KickFollow>>(
      KickFollowsController.new,
    );
