import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// The app's own theme (lib/main.dart), with Roboto so text draws as glyphs:
/// flutter_test's default font is Ahem, which paints every letter as a block.
ThemeData goldenTheme() => ThemeData(
  colorSchemeSeed: const Color(0xFFCC2B36),
  brightness: Brightness.dark,
  fontFamily: 'Roboto',
);

/// Pumps [child] in the app theme at [size] logical pixels (2x) and compares it
/// to `goldens/<name>.png`. Refresh with
/// `flutter test --update-goldens --tags golden`.
///
/// [child] is placed in a Scaffold body; pass a widget that sizes itself or
/// fills [size]. [overrides] are Riverpod overrides for widgets that read
/// providers. [settle] false is for widgets with endless animations
/// (spinners), which would never settle.
Future<void> expectGolden(
  WidgetTester tester,
  String name,
  Widget child, {
  Size size = const Size(400, 300),
  List<Override> overrides = const [],
  bool settle = true,
  Alignment alignment = Alignment.center,
}) async {
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: goldenTheme(),
        home: Scaffold(
          body: Align(alignment: alignment, child: child),
        ),
      ),
    ),
  );
  settle
      ? await tester.pumpAndSettle()
      : await tester.pump(const Duration(milliseconds: 100));

  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );
}
