import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_video.dart';
import 'kick_data.dart';
import 'kick_theme.dart';
import 'kick_video_card.dart';

/// How many past broadcasts the channel page shows.
const latestShown = 3;

/// A channel's past broadcasts as a grid. Both builds draw it; the platform
/// decides what opening one does.
class KickVideosSection extends ConsumerWidget {
  const KickVideosSection({
    required this.channel,
    required this.onOpen,
    this.currentUuid,
    super.key,
  });

  final String channel;
  final ValueChanged<KickVideo> onOpen;
  final String? currentUuid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final videos = ref.watch(kickChannelVideosProvider(channel));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Past broadcasts',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        switch (videos) {
          AsyncData(:final value) when value.isEmpty => const Text(
            'No past broadcasts.',
            style: TextStyle(color: kickMuted),
          ),
          // Kick lists newest first and its endpoint takes no limit.
          AsyncData(:final value) => GridView.builder(
            shrinkWrap: true,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 320,
              mainAxisExtent: 250,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
            ),
            itemCount: math.min(value.length, latestShown),
            itemBuilder: (_, i) => Consumer(
              builder: (_, ref, _) => KickVideoCard(
                video: value[i],
                thumbnailUrl: ref
                    .watch(kickVideoThumbnailProvider(value[i].uuid))
                    .value,
                current: value[i].uuid == currentUuid,
                onOpen: () => onOpen(value[i]),
              ),
            ),
          ),
          AsyncError(:final error) => Row(
            children: [
              Expanded(
                child: Text('$error', style: const TextStyle(color: kickMuted)),
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(kickChannelVideosProvider(channel)),
                child: const Text('Retry'),
              ),
            ],
          ),
          _ => const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        },
      ],
    );
  }
}
