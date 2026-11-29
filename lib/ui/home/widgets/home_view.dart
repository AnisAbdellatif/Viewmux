import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/kick_follow.dart';
import '../../follows/widgets/following_section.dart';
import '../../player/controllers/video_loader.dart';

/// What a tab shows before it has been given anything to play.
///
/// There is no subscription feed. Watching starts from the field above —
/// paste a link, or type words to search — or from a Kick channel followed
/// here, which is the one list this screen keeps.
class HomeView extends StatelessWidget {
  const HomeView({required this.onOpenChannel, super.key});

  /// A followed Kick channel was clicked.
  final ValueChanged<FollowedChannel> onOpenChannel;

  @override
  Widget build(BuildContext context) {
    // Centred while it fits, scrolling once a long follows list does not.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Welcome(),
                    const SizedBox(height: 36),
                    FollowingSection(onOpen: onOpenChannel),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Welcome extends ConsumerWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final canResolve = ref.watch(canResolveProvider);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.smart_display_outlined,
              size: 52,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text('Viewmux', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'Paste a YouTube video or Kick channel link in the field '
              'above to watch it, or type anything else to search YouTube.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!canResolve) ...[
              const SizedBox(height: 20),
              Text(
                'yt-dlp was not found, so YouTube will not play until it is '
                'on your PATH or beside the app. Kick channels still do.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
