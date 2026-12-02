import 'package:material_ui/material_ui.dart';

/// Playback speed picker.
///
/// Offered only for videos: a broadcast played fast runs into the live edge
/// and one played slow falls steadily behind it, so the button is hidden
/// rather than disabled on a live stream — there is nothing there to explain.
class SpeedMenu extends StatelessWidget {
  const SpeedMenu({
    required this.rates,
    required this.current,
    required this.onSelected,
    required this.onOpenChanged,
    super.key,
  });

  final List<double> rates;
  final double current;
  final ValueChanged<double> onSelected;

  /// Fires as the menu opens and closes, so an overlaid control bar can stay
  /// visible while the menu is on screen.
  final ValueChanged<bool> onOpenChanged;

  /// `1x`, `1.25x` — trailing zeros dropped so the button stays narrow.
  static String label(double rate) {
    final text = rate == rate.roundToDouble()
        ? rate.toStringAsFixed(0)
        : rate.toString();
    return '${text}x';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MenuAnchor(
      onOpen: () => onOpenChanged(true),
      onClose: () => onOpenChanged(false),
      menuChildren: [
        for (final rate in rates)
          MenuItemButton(
            onPressed: () => onSelected(rate),
            leadingIcon: Icon(
              Icons.check,
              size: 18,
              color: rate == current
                  ? theme.colorScheme.primary
                  : Colors.transparent,
            ),
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                rate == 1 ? 'Normal' : label(rate),
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
      ],
      builder: (context, controller, _) => TextButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.speed_outlined, size: 20),
        label: Text(label(current)),
      ),
    );
  }
}
