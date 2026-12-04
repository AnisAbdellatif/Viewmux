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
          AsyncData(:final value) => LayoutBuilder(
            builder: (context, constraints) {
              const maxExtent = 320.0;
              const spacing = 16.0;
              final width = constraints.maxWidth;
              final columns = math.max(
                1,
                (width / (maxExtent + spacing)).ceil(),
              );
              final cardWidth = (width - spacing * (columns - 1)) / columns;

              return GridView.builder(
                shrinkWrap: true,
                primary: false,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  // The thumbnail scales with width while the caption stays
                  // fixed in font size, so a static extent overflows on wider
                  // cards or larger text scales.
                  mainAxisExtent: cardWidth * 9 / 16 + _captionHeight(context),
                  crossAxisSpacing: spacing,
                  mainAxisSpacing: spacing,
                ),
                itemCount: math.min(value.length, latestShown),
                itemBuilder: (_, i) => KickVideoCard(
                  video: value[i],
                  thumbnailUrl: value[i].thumbnailUrl,
                  current: value[i].uuid == currentUuid,
                  onOpen: () => onOpen(value[i]),
                ),
              );
            },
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

/// Height of everything below a [KickVideoCard] thumbnail: gap, two-line
/// title, details line and category line, scaled with the viewer's text size.
double _captionHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  final factor = Theme.of(context).textTheme.bodyMedium?.height ?? 1.45;
  double line(double fontSize, [int lines = 1]) =>
      scaler.scale(fontSize) * factor * lines;

  return 10 + // gap under the thumbnail
      line(13, 2) + // title
      4 +
      line(12) + // date · views
      2 +
      line(11) + // category
      2; // rounding slack
}
