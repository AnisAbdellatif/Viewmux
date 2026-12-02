import 'package:material_ui/material_ui.dart';

import '../../../domain/models/media_track.dart';

/// Audio language picker for the open video.
///
/// Only worth showing when the video actually carries dubs — most do not, and
/// a menu with one entry is noise. The original is marked, because a dub is
/// otherwise indistinguishable until you hear it.
class AudioMenu extends StatelessWidget {
  const AudioMenu({
    required this.tracks,
    required this.current,
    required this.onSelected,
    required this.onOpenChanged,
    super.key,
  });

  final List<AudioTrack> tracks;
  final AudioTrack? current;
  final ValueChanged<AudioTrack> onSelected;

  /// Fires as the menu opens and closes, so the overlaid control bar can stay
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
              child: Text(track.label, style: theme.textTheme.bodyMedium),
            ),
          ),
      ],
      builder: (context, controller, _) => TextButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.translate, size: 18),
        label: Text(_short(current)),
      ),
    );
  }

  /// The bar is crowded, so the button shows the tag rather than the full
  /// name; the menu spells each one out.
  static String _short(AudioTrack? track) => switch (track?.language) {
    null => 'Audio',
    final tag => tag.split('-').first.toUpperCase(),
  };
}
