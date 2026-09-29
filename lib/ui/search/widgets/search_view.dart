import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/feed_video.dart';
import '../../common/widgets/video_grid.dart';
import '../controllers/search_controller.dart';

/// Results for one query.
class SearchView extends ConsumerWidget {
  const SearchView({
    required this.query,
    required this.onOpenVideo,
    super.key,
  });

  final String query;
  final ValueChanged<FeedVideo> onOpenVideo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final results = ref.watch(searchProvider(query));
    return switch (results) {
      AsyncError(:final error) => ListMessage(
        icon: Icons.search_off,
        title: 'Search failed',
        detail: '$error',
        onRetry: () => ref.invalidate(searchProvider(query)),
      ),
      AsyncData(:final value) when value.isEmpty => ListMessage(
        icon: Icons.search_off,
        title: 'No results',
        detail: 'Nothing came back for “$query”.',
      ),
      AsyncData(:final value) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Text(
              'Results for “$query”',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Expanded(
            child: VideoGrid(videos: value, onOpenVideo: onOpenVideo),
          ),
        ],
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}
