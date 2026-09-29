import 'package:flutter/material.dart';

import '../../../domain/models/media_track.dart';

/// Quality picker for the open video.
///
/// Every entry was resolved in the original yt-dlp call, so switching is a
/// local choice rather than another process launch. The codec is shown
/// alongside the resolution because at 1440p and above YouTube only offers
/// VP9 and AV1, and which one decodes in hardware varies by machine.
class QualityMenu extends StatelessWidget {
  const QualityMenu({
    required this.tracks,
    required this.current,
    required this.onSelected,
    required this.onOpenChanged,
    super.key,
  });

  final List<VideoTrack> tracks;
  final VideoTrack? current;
  final ValueChanged<VideoTrack> onSelected;

  /// Fires as the menu opens and closes, so an overlaid control bar can stay
  /// visible while the menu is on screen.
  final ValueChanged<bool> onOpenChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MenuAnchor(
      onOpen: () => onOpenChanged(true),
      onClose: () => onOpenChanged(false),
      menuChildren: [
        for (final track in tracks)
          MenuItemButton(
            onPressed: () => onSelected(track),
            leadingIcon: Icon(
              Icons.check,
              size: 18,
              color: track.formatId == current?.formatId
                  ? theme.colorScheme.primary
                  : Colors.transparent,
            ),
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 78,
                    child: Text(
                      track.label,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    track.detailLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
      builder: (context, controller, _) => TextButton.icon(
        onPressed: tracks.isEmpty
            ? null
            : () => controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.high_quality_outlined, size: 20),
        label: Text(current?.label ?? 'Quality'),
      ),
    );
  }
}
