import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/kick_follows_controller.dart';

/// Follow or unfollow the Kick channel playing, beside its name over the
/// picture.
///
/// Local only: it adds the channel to the list on Home and tells Kick
/// nothing. The name and picture go with it so that list can be drawn before
/// Kick has answered.
class KickFollowButton extends ConsumerWidget {
  const KickFollowButton({
    required this.slug,
    this.name,
    this.avatarUrl,
    super.key,
  });

  final String slug;
  final String? name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = slug.toLowerCase();
    final following = ref.watch(
      kickFollowsProvider.select(
        (follows) => follows.any((follow) => follow.slug == key),
      ),
    );
    final follows = ref.read(kickFollowsProvider.notifier);
    final theme = Theme.of(context);

    return Tooltip(
      message: following
          ? 'Unfollow — remove from Home'
          : 'Follow — list on Home, on this computer only',
      child: Material(
        // The same floating pill as the Chat toggle: it sits over whatever
        // the picture is showing.
        color: Colors.black.withValues(alpha: 0.55),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: following
              ? () => follows.unfollow(slug)
              : () => follows.follow(slug, name: name, avatarUrl: avatarUrl),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  following ? Icons.favorite : Icons.favorite_border,
                  size: 14,
                  color: Colors.white,
                ),
                const SizedBox(width: 6),
                Text(
                  following ? 'Following' : 'Follow',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
