import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Mute button with a vertical slider that pops up above it on hover. The
/// popup lives in the app overlay, outside the bar's hover region, so it pins
/// the controls while open (see `controlsPinnedProvider`).
class VolumeControl extends StatefulWidget {
  const VolumeControl({
    required this.volume,
    required this.onChanged,
    required this.onToggleMute,
    required this.onOpenChanged,
    super.key,
  });

  final double volume;
  final ValueChanged<double> onChanged;
  final VoidCallback onToggleMute;
  final ValueChanged<bool> onOpenChanged;

  @override
  State<VolumeControl> createState() => VolumeControlState();
}

class VolumeControlState extends State<VolumeControl> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  Timer? _hide;

  void _show() {
    _hide?.cancel();
    if (_portal.isShowing) return;
    _portal.show();
    widget.onOpenChanged(true);
  }

  // A short grace period lets the pointer cross from the icon to the popup.
  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 250), () {
      if (!_portal.isShowing) return;
      _portal.hide();
      widget.onOpenChanged(false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final muted = widget.volume == 0;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) => CompositedTransformFollower(
        link: _link,
        targetAnchor: Alignment.topCenter,
        followerAnchor: Alignment.bottomCenter,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: MouseRegion(
            onEnter: (_) => _show(),
            onExit: (_) => _scheduleHide(),
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(8),
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: SizedBox(
                width: 40,
                height: 140,
                // Quarter turn so the slider's left (0) end is at the bottom.
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Slider(
                    value: widget.volume,
                    onChanged: widget.onChanged,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: MouseRegion(
          onEnter: (_) => _show(),
          onExit: (_) => _scheduleHide(),
          child: IconButton(
            tooltip: muted ? 'Unmute' : 'Mute',
            icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
            onPressed: widget.onToggleMute,
          ),
        ),
      ),
    );
  }
}
