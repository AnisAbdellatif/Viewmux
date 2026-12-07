import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/domain/models/kick_video.dart';
import 'package:viewmux/ui/kick/kick_data.dart';
import 'package:viewmux/ui/kick/kick_sidebar.dart';

class _HistorySource implements KickChannelSource {
  final requested = <String>[];

  @override
  Future<List<KickVideo>> channelVideos(String slug) async {
    requested.add(slug);
    return [
      KickVideo(
        uuid: slug,
        title: slug,
        startedAt: DateTime.utc(2026, 1, slug == 'zed' ? 2 : 1),
      ),
    ];
  }

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('$invocation');
}

void main() {
  testWidgets('defers offline history until Following opens', (tester) async {
    final history = _HistorySource();
    final container = ProviderContainer(
      overrides: [kickChannelSourceProvider.overrideWithValue(history)],
    );
    container.read(sidebarFoldedProvider.notifier).toggle('followed');
    container.read(sidebarFoldedProvider.notifier).toggle('hideOffline');
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: KickSidebar(
                expanded: true,
                followed: const [
                  KickChannelStatus(slug: 'ada', name: 'Ada'),
                  KickChannelStatus(slug: 'zed', name: 'Zed'),
                ],
                recommended: const [],
                followedHeading: 'Following',
                emptyFollowedLabel: 'No follows',
                onSelect: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(history.requested, isEmpty);
      expect(find.text('Ada'), findsNothing);

      await tester.tap(find.text('Following'));
      await tester.pumpAndSettle();
      expect(history.requested, unorderedEquals(['ada', 'zed']));
      expect(
        tester.getTopLeft(find.text('Zed')).dy,
        lessThan(tester.getTopLeft(find.text('Ada')).dy),
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    }
  });

  testWidgets('lists live and offline follows plus recommendations', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sidebarFoldedProvider.overrideWithBuild((ref, n) => const {}),
        ],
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
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'VOD contract allows tapping live channel, current channel no-ops',
    (tester) async {
      const channel = KickChannelStatus(
        slug: 'xqc',
        name: 'xQc',
        live: KickLiveSession(category: 'Just Chatting'),
      );
      final selected = <String>[];

      Widget buildSidebar({String? currentSlug}) => ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: KickSidebar(
              expanded: true,
              followed: const [channel],
              recommended: const [],
              followedHeading: 'FOLLOWED CHANNELS',
              emptyFollowedLabel: 'No follows',
              currentSlug: currentSlug,
              onSelect: selected.add,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildSidebar());
      await tester.pump();
      await tester.tap(find.text('xQc'));
      await tester.pump();
      expect(selected, ['xqc']);

      await tester.pumpWidget(buildSidebar(currentSlug: 'XQC'));
      await tester.pump();
      await tester.tap(find.text('xQc'));
      await tester.pump();
      expect(selected, ['xqc']);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'manual refresh button works expanded, collapsed, and refreshing',
    (tester) async {
      var refreshes = 0;

      Widget buildSidebar({
        required bool expanded,
        VoidCallback? onRefresh,
        bool refreshing = false,
      }) => ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: KickSidebar(
              expanded: expanded,
              followed: const [],
              recommended: const [],
              followedHeading: 'FOLLOWED CHANNELS',
              emptyFollowedLabel: 'No follows',
              onSelect: (_) {},
              onRefresh: onRefresh,
              refreshing: refreshing,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildSidebar(expanded: true));
      expect(find.byIcon(Icons.refresh), findsNothing);

      await tester.pumpWidget(
        buildSidebar(expanded: true, onRefresh: () => refreshes++),
      );
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      expect(refreshes, 1);

      // Manual refresh resets the 1-minute timer rather than firing right away.
      await tester.pump(const Duration(seconds: 59));
      expect(refreshes, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(refreshes, 2);

      await tester.pumpWidget(
        buildSidebar(expanded: false, onRefresh: () => refreshes++),
      );
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      expect(refreshes, 3);

      await tester.pumpWidget(
        buildSidebar(
          expanded: true,
          onRefresh: () => refreshes++,
          refreshing: true,
        ),
      );
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(refreshes, 3);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
