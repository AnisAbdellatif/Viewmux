import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Draws normalized buffered/cached `[0, 1]` intervals along the unplayed
/// portion of a [Slider] track on top of Material's track.
///
/// Material's `secondaryTrackValue` anchors to the thumb and cannot represent
/// disjoint cached regions or separate gaps, so callers omit it and supply
/// normalized `(start, end)` intervals here instead.
class BufferedTrackShape extends RoundedRectSliderTrackShape {
  const BufferedTrackShape({required this.ranges});

  /// Normalized `[0, 1]` intervals to paint along the track.
  final Iterable<({double start, double end})> ranges;

  /// Opaque neutral tone distinguishable from both the played track/thumb and
  /// the quiet inactive track.
  static Color secondaryTrackColor(ThemeData theme) => Color.lerp(
    theme.colorScheme.surfaceContainerHighest,
    theme.colorScheme.onSurface,
    0.55,
  )!;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );

    if (!isEnabled) return;
    final colour = sliderTheme.secondaryActiveTrackColor;
    if (colour == null || ranges.isEmpty) return;

    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (track.isEmpty) return;

    final paint = Paint()..color = colour;
    final canvas = context.canvas;
    canvas.save();
    try {
      canvas.clipRRect(
        RRect.fromRectAndRadius(track, Radius.circular(track.height / 2)),
      );
      for (final range in ranges) {
        if (!range.start.isFinite ||
            !range.end.isFinite ||
            range.end <= range.start) {
          continue;
        }
        final start = range.start.clamp(0.0, 1.0);
        final end = range.end.clamp(0.0, 1.0);
        if (end <= start) continue;

        final double left;
        final double right;
        if (textDirection == TextDirection.rtl) {
          final from = track.right - track.width * start;
          final to = track.right - track.width * end;
          left = to;
          right = math.min(from, thumbCenter.dx);
        } else {
          final from = track.left + track.width * start;
          final to = track.left + track.width * end;
          left = math.max(from, thumbCenter.dx);
          right = to;
        }
        if (right <= left) continue;
        canvas.drawRect(
          Rect.fromLTRB(left, track.top, right, track.bottom),
          paint,
        );
      }
    } finally {
      canvas.restore();
    }
  }
}
