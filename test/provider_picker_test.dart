import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/media_ref.dart';
import 'package:viewmux/domain/models/tab_route.dart';
import 'package:viewmux/ui/home/widgets/provider_picker.dart';
import 'package:viewmux/ui/shell/controllers/navigation_controller.dart';

void main() {
  group('ProviderHomeRoute', () {
    test('equality and hash code behave correctly', () {
      const youtube1 = ProviderHomeRoute(MediaSite.youtube);
      const youtube2 = ProviderHomeRoute(MediaSite.youtube);
      const kick = ProviderHomeRoute(MediaSite.kick);

      expect(youtube1, equals(youtube2));
      expect(youtube1.hashCode, equals(youtube2.hashCode));
      expect(youtube1, isNot(equals(kick)));
      expect(youtube1, isNot(equals(const HomeRoute())));
    });
  });

  group('ProviderPickerView', () {
    testWidgets('renders title, YouTube card, and Kick card', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: ProviderPickerView(tabId: 1)),
          ),
        ),
      );

      expect(find.text('Choose a platform'), findsOneWidget);
      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('Videos, music and live streams'), findsOneWidget);
      expect(find.text('Kick'), findsOneWidget);
      expect(find.text('Live streams and communities'), findsOneWidget);
    });

    testWidgets(
      'tapping YouTube card navigates to ProviderHomeRoute(youtube)',
      (tester) async {
        late ProviderContainer container;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container = ProviderContainer(),
            child: const MaterialApp(
              home: Scaffold(body: ProviderPickerView(tabId: 1)),
            ),
          ),
        );

        expect(
          container.read(navigationProvider(1)).current,
          equals(const HomeRoute()),
        );

        await tester.tap(find.text('YouTube'));
        await tester.pumpAndSettle();

        expect(
          container.read(navigationProvider(1)).current,
          equals(const ProviderHomeRoute(MediaSite.youtube)),
        );
      },
    );

    testWidgets('tapping Kick card navigates to ProviderHomeRoute(kick)', (
      tester,
    ) async {
      late ProviderContainer container;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container = ProviderContainer(),
          child: const MaterialApp(
            home: Scaffold(body: ProviderPickerView(tabId: 1)),
          ),
        ),
      );

      expect(
        container.read(navigationProvider(1)).current,
        equals(const HomeRoute()),
      );

      await tester.tap(find.text('Kick'));
      await tester.pumpAndSettle();

      expect(
        container.read(navigationProvider(1)).current,
        equals(const ProviderHomeRoute(MediaSite.kick)),
      );
    });
  });
}
