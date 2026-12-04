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
    super.key,
  });

  final List<Duration> targets;
  final Duration current;
  final bool catchingUp;
  final VoidCallback goLive;
  final ValueChanged<Duration> onSelected;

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
        label: Text('${current.inSeconds} s${catchingUp ? ' ▸▸' : ''}'),
      ),
    );
  }
}
