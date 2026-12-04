import 'package:material_ui/material_ui.dart';

/// Latency target picker for a Kick broadcast: how close to the live edge
/// playback is kept by speeding up a little. Hidden on anything else.
class LatencyMenu extends StatelessWidget {
  const LatencyMenu({
    required this.targets,
    required this.current,
    required this.goLive,
    required this.catchingUp,
    required this.onSelected,
    required this.onOpenChanged,
    this.rewinds = const [],
    this.rewound,
    this.onRewind,
    super.key,
  });

  final List<Duration> targets;
  final Duration current;
  final bool catchingUp;
  final VoidCallback goLive;
  final ValueChanged<Duration> onSelected;

  /// How far back it offers to go; empty when nothing is being recorded.
  final List<Duration> rewinds;

  /// How far back playback currently is, or null at the live edge.
  final Duration? rewound;
  final ValueChanged<Duration>? onRewind;

  /// Fires as the menu opens and closes, so the control bar stays up.
  final ValueChanged<bool> onOpenChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MenuAnchor(
      onOpen: () => onOpenChanged(true),
      onClose: () => onOpenChanged(false),
      menuChildren: [
        MenuItemButton(onPressed: goLive, child: const Text('Go live')),
        for (final back in rewinds)
          MenuItemButton(
            onPressed: () => onRewind?.call(back),
            leadingIcon: Icon(
              Icons.history,
              size: 18,
              color: rewound == back
                  ? theme.colorScheme.primary
                  : Colors.transparent,
            ),
            child: Text('Rewind ${back.inSeconds} s'),
          ),
        if (rewinds.isNotEmpty) const Divider(height: 1),
        for (final target in targets)
          MenuItemButton(
            onPressed: () => onSelected(target),
            leadingIcon: Icon(
              Icons.check,
              size: 18,
              color: target == current
                  ? theme.colorScheme.primary
                  : Colors.transparent,
            ),
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '${target.inSeconds} s',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
      ],
      builder: (context, controller, _) => TextButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.timer_outlined, size: 20),
        label: Text(
          rewound != null
              ? '−${rewound!.inSeconds} s'
              : '${current.inSeconds} s${catchingUp ? ' ▸▸' : ''}',
        ),
      ),
    );
  }
}
