import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:viewmux/ui/player/widgets/buffered_track_shape.dart';

class _RecordingCanvas extends Fake implements Canvas {
  final List<Rect> rects = [];
  RRect? clippedRRect;
  int saveCount = 0;
  int restoreCount = 0;

  @override
  void save() => saveCount++;

  @override
  void restore() => restoreCount++;

  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) =>
      clippedRRect = rrect;

  @override
  void drawRRect(RRect rrect, Paint paint) {}

  @override
  void drawRect(Rect rect, Paint paint) => rects.add(rect);
}

class _FakePaintingContext extends Fake implements PaintingContext {
  _FakePaintingContext(this.canvas);

  @override
  final _RecordingCanvas canvas;
}

class _FixedSizeBox extends RenderBox {
  _FixedSizeBox(this._size);

  final Size _size;

  @override
  Size get size => _size;
}

void main() {
  const sliderTheme = SliderThemeData(
    trackHeight: 4,
    activeTrackColor: Colors.red,
    inactiveTrackColor: Colors.grey,
    disabledActiveTrackColor: Colors.grey,
    disabledInactiveTrackColor: Colors.grey,
    secondaryActiveTrackColor: Colors.white,
    thumbShape: RoundSliderThumbShape(enabledThumbRadius: 10),
    overlayShape: RoundSliderOverlayShape(overlayRadius: 24),
  );
  // With overlayRadius 24, track spans x=[24, 224] (width 200) and y=[22, 26].
  final parentBox = _FixedSizeBox(const Size(248, 48));
  const ranges = [(start: 0.1, end: 0.3), (start: 0.5, end: 0.8)];

  test('paints separated intervals with gap and clips at thumb in LTR', () {
    final canvas = _RecordingCanvas();
    const BufferedTrackShape(ranges: ranges).paint(
      _FakePaintingContext(canvas),
      Offset.zero,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: const AlwaysStoppedAnimation(1),
      textDirection: TextDirection.ltr,
      thumbCenter: const Offset(64, 24), // 20% across [24, 224]
      isEnabled: true,
    );

    expect(canvas.saveCount, 1);
    expect(canvas.restoreCount, 1);
    expect(
      canvas.clippedRRect,
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(24, 22, 224, 26),
        const Radius.circular(2),
      ),
    );
    expect(canvas.rects, const [
      Rect.fromLTRB(64, 22, 84, 26),
      Rect.fromLTRB(124, 22, 184, 26),
    ]);
    expect(canvas.rects[0].right, lessThan(canvas.rects[1].left));
  });

  test('mirrors separated intervals and clips at thumb in RTL', () {
    final canvas = _RecordingCanvas();
    const BufferedTrackShape(ranges: ranges).paint(
      _FakePaintingContext(canvas),
      Offset.zero,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: const AlwaysStoppedAnimation(1),
      textDirection: TextDirection.rtl,
      thumbCenter: const Offset(184, 24), // 20% from right of [24, 224]
      isEnabled: true,
    );

    expect(canvas.saveCount, 1);
    expect(canvas.restoreCount, 1);
    expect(canvas.rects, const [
      Rect.fromLTRB(164, 22, 184, 26),
      Rect.fromLTRB(64, 22, 124, 26),
    ]);
    expect(canvas.rects[1].right, lessThan(canvas.rects[0].left));
  });
}
