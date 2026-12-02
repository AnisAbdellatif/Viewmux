import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/ui/kick/kick_sidebar.dart';

void main() {
  testWidgets('lists live and offline follows plus recommendations', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: KickSidebar(
              expanded: true,
              followed: const [
                KickChannelStatus(
                  slug: 'liv',
                  name: 'Live Follow',
                  live: KickLiveSession(category: 'IRL'),
                ),
                KickChannelStatus(slug: 'off', name: 'Offline Follow'),
              ],
              recommended: const [
                KickChannelStatus(
                  slug: 'other',
                  name: 'Suggested',
                  live: KickLiveSession(category: 'Music'),
                ),
              ],
              followedHeading: 'Viewmux follows',
              emptyFollowedLabel: 'No follows',
              onSelect: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Follow'), findsOneWidget);
    expect(find.text('Offline Follow'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('RECOMMENDED'), findsOneWidget);
    expect(find.text('Suggested'), findsOneWidget);
  });
}
