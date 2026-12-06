@Tags(['golden'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/data/repositories/kick_follows_repository.dart';
import 'package:viewmux/domain/models/feed_video.dart';
import 'package:viewmux/domain/models/kick_account.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/domain/models/media_ref.dart';
import 'package:viewmux/domain/models/media_track.dart';
import 'package:viewmux/domain/models/tab_route.dart';
import 'package:viewmux/ui/auth/controllers/kick_auth_controller.dart';
import 'package:viewmux/ui/home/widgets/home_view.dart';
import 'package:viewmux/ui/home/controllers/youtube_home.dart';
import 'package:viewmux/ui/home/widgets/kick_home_view.dart';
import 'package:viewmux/ui/home/widgets/provider_picker.dart';
import 'package:viewmux/ui/player/controllers/video_loader.dart';
import 'package:viewmux/ui/player/widgets/kick_channel_view.dart';
import 'package:viewmux/ui/player/widgets/quality_menu.dart';
import 'package:viewmux/ui/player/widgets/search_field.dart';
import 'package:viewmux/ui/search/controllers/search_controller.dart';
import 'package:viewmux/ui/search/widgets/search_view.dart';
import 'package:viewmux/ui/shell/controllers/navigation_controller.dart';
import 'package:viewmux/ui/shell/controllers/tabs_controller.dart';
import 'package:viewmux/ui/shell/widgets/tab_strip.dart';

import '../support/fake_preferences_store.dart';
import 'golden_harness.dart';

/// Mounts [TabStrip] after running [seed] once, so the real tab and
/// navigation notifiers can be put in a state.
class _Seed extends ConsumerStatefulWidget {
  const _Seed({required this.seed});

  final void Function(WidgetRef ref) seed;

  @override
  ConsumerState<_Seed> createState() => _SeedState();
}

class _SeedState extends ConsumerState<_Seed> {
  @override
  void initState() {
    super.initState();
    Future(() => widget.seed(ref));
  }

  @override
  Widget build(BuildContext context) => const TabStrip();
}

final class _SignedOutKick extends KickAuthController {
  @override
  Future<KickAccount?> build() async => null;
}

// -- Fixed data --

final _url = Uri.parse('https://example.invalid/stream');

VideoTrack _track(
  String id,
  int height, {
  int? fps,
  String codec = 'avc1.64002a',
  double? kbps,
  bool hls = false,
}) => VideoTrack(
  formatId: id,
  url: _url,
  codec: codec,
  height: height,
  fps: fps,
  bitrateKbps: kbps,
  isAdaptive: hls,
);

final _ladder = [
  _track('299', 1080, fps: 60, kbps: 7400, hls: true),
  _track('248', 1080, codec: 'vp09.00.40.08', kbps: 2600),
  _track('136', 720, fps: 60, kbps: 3200, hls: true),
  _track('135', 480, kbps: 900),
];

/// expectGolden, then unmount so a widget's periodic timer does not outlive
/// the test.
Future<void> _shot(
  WidgetTester tester,
  String name,
  Widget child, {
  Size size = const Size(400, 300),
  List<Override> overrides = const [],
  bool settle = true,
  Alignment alignment = Alignment.center,
}) async {
  await expectGolden(
    tester,
    name,
    child,
    size: size,
    overrides: overrides,
    settle: settle,
    alignment: alignment,
  );
  await tester.pumpWidget(const SizedBox());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QualityMenu', () {
    Future<void> pump(WidgetTester tester, {required bool open}) async {
      tester.view
        ..physicalSize = const Size(360, 320) * 2
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: goldenTheme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: QualityMenu(
                tracks: _ladder,
                current: _ladder.first,
                onSelected: (_) {},
                onOpenChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      if (open) {
        await tester.tap(find.byType(TextButton));
      }
      await tester.pumpAndSettle();
    }

    testWidgets('closed', (tester) async {
      await pump(tester, open: false);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/shell_quality_menu_closed.png'),
      );
    });

    testWidgets('open', (tester) async {
      await pump(tester, open: true);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/shell_quality_menu_open.png'),
      );
    });
  });

  group('SearchField', () {
    testWidgets('with a query', (tester) async {
      await _shot(
        tester,
        'shell_search_field_query',
        SearchField(onSubmit: (_) {}, busy: false, initialText: 'lofi beats'),
        size: const Size(640, 80),
      );
    });

    testWidgets('empty', (tester) async {
      await _shot(
        tester,
        'shell_search_field_empty',
        SearchField(onSubmit: (_) {}, busy: false),
        size: const Size(640, 80),
      );
    });

    testWidgets('busy', (tester) async {
      await _shot(
        tester,
        'shell_search_field_busy',
        SearchField(
          onSubmit: (_) {},
          busy: true,
          initialText: 'https://kick.com/xqc',
        ),
        size: const Size(640, 80),
        settle: false,
      );
    });
  });

  group('TabStrip', () {
    // The real controllers: they build no player until a tab is on a watch
    // page, and the fake ones cannot be written (the controllers are final).
    // Audible and muted tabs therefore cannot be shown here.
    Widget seeded(void Function(WidgetRef ref) seed) => _Seed(seed: seed);

    void mixed(WidgetRef ref) {
      final tabs = ref.read(tabsProvider.notifier);
      tabs
        ..open()
        ..open()
        ..open()
        ..openSettings();
      ref
          .read(navigationProvider(1).notifier)
          .go(const ProviderHomeRoute(MediaSite.kick));
      ref
          .read(navigationProvider(2).notifier)
          .go(const ProviderHomeRoute(MediaSite.youtube));
      ref
          .read(navigationProvider(3).notifier)
          .go(const SearchRoute('lofi beats and a very long query'));
      tabs.select(2);
    }

    testWidgets('home, provider, search, settings', (tester) async {
      await _shot(
        tester,
        'shell_tab_strip_mixed',
        seeded(mixed),
        size: const Size(1100, 60),
        alignment: Alignment.topCenter,
      );
    });

    testWidgets('narrow, tabs at their minimum width', (tester) async {
      await _shot(
        tester,
        'shell_tab_strip_narrow',
        seeded(mixed),
        size: const Size(560, 60),
        alignment: Alignment.topCenter,
      );
    });

    testWidgets('a lone new tab', (tester) async {
      await _shot(
        tester,
        'shell_tab_strip_single',
        seeded((_) {}),
        size: const Size(600, 60),
        alignment: Alignment.topCenter,
      );
    });
  });

  group('Home', () {
    testWidgets('YouTube homepage', (tester) async {
      await _shot(
        tester,
        'shell_home_view',
        HomeView(onOpenVideo: (_) {}),
        size: const Size(1000, 620),
        overrides: [
          canResolveProvider.overrideWithValue(true),
          youtubeSignedInProvider.overrideWithValue(true),
          // The real one would read the keychain and run yt-dlp.
          subscriptionsProvider.overrideWith((_) async => const []),
          videoDetailsProvider.overrideWith((_, _) async => null),
          cardAvatarProvider.overrideWith((_, _) async => null),
          youtubeProgressProvider.overrideWith(
            (_) async => const {'abcdefghijk': 0.35},
          ),
          sharedPreferencesProvider.overrideWithValue(
            FakePreferencesStore({
              PreferenceKeys.watchProgress: '{"abcdefghijk":[210000,600000,1]}',
            }),
          ),
          videoVotesProvider.overrideWith(
            (_, _) async => (
              publishedAt: null,
              viewCount: null,
              likeCount: 12400,
              dislikeCount: 530,
            ),
          ),
          homeVideosProvider(null).overrideWith(
            (_) async => const [
              FeedVideo(
                id: 'abcdefghijk',
                title: 'A day on the coast',
                channelTitle: 'Coastal walks',
                channelId: 'coast',
              ),
            ],
          ),
        ],
      );
    });

    testWidgets('yt-dlp missing', (tester) async {
      await _shot(
        tester,
        'shell_home_view_no_ytdlp',
        HomeView(onOpenVideo: (_) {}),
        size: const Size(600, 420),
        overrides: [canResolveProvider.overrideWithValue(false)],
      );
    });

    testWidgets('provider picker', (tester) async {
      await _shot(
        tester,
        'shell_provider_picker',
        const ProviderPickerView(tabId: 1),
        size: const Size(900, 500),
      );
    });

    testWidgets('provider picker, narrow', (tester) async {
      await _shot(
        tester,
        'shell_provider_picker_narrow',
        const ProviderPickerView(tabId: 1),
        size: const Size(420, 640),
      );
    });

    Future<void> kickHome(
      WidgetTester tester,
      String name,
      List<KickFollow> follows,
      Future<KickChannelStatus> Function(String) fetch, {
      List<KickChannelStatus> recommended = const [],
    }) async {
      FlutterSecureStorage.setMockInitialValues({});
      await _shot(
        tester,
        name,
        const KickHomeView(tabId: 1),
        size: const Size(1280, 800),
        alignment: Alignment.topLeft,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(
            FakePreferencesStore({
              if (follows.isNotEmpty)
                PreferenceKeys.kickFollows: KickFollow.encodeList(follows),
            }),
          ),
          kickFollowsRepositoryProvider.overrideWithValue(
            KickFollowsRepository(fetch: fetch),
          ),
          kickAuthProvider.overrideWith(_SignedOutKick.new),
          // Else it asks kick.com, which is a network call.
          recommendedChannelsProvider.overrideWith((ref) async => recommended),
        ],
      );
    }

    testWidgets('Kick home, live and offline follows', (tester) async {
      await kickHome(
        tester,
        'shell_kick_home_follows',
        [
          KickFollow(slug: 'streamer1', name: 'Streamer One'),
          KickFollow(slug: 'streamer2', name: 'Streamer Two'),
          KickFollow(slug: 'streamer3', name: 'Streamer Three'),
        ],
        (slug) async => switch (slug) {
          'streamer1' => const KickChannelStatus(
            slug: 'streamer1',
            name: 'Streamer One',
            live: KickLiveSession(
              title: 'Playing Big Game',
              viewerCount: 12500,
              category: 'Gaming',
            ),
          ),
          'streamer2' => const KickChannelStatus(
            slug: 'streamer2',
            name: 'Streamer Two',
            live: KickLiveSession(
              title: 'Just chatting with the community',
              viewerCount: 842,
              category: 'Just Chatting',
            ),
          ),
          _ => KickChannelStatus(slug: slug, name: 'Streamer Three'),
        },
        recommended: const [
          KickChannelStatus(
            slug: 'rec1',
            name: 'Recommended One',
            live: KickLiveSession(viewerCount: 3100, category: 'Music'),
          ),
          KickChannelStatus(slug: 'rec2', name: 'Recommended Two'),
        ],
      );
    });

    testWidgets('Kick home, no follows', (tester) async {
      await kickHome(
        tester,
        'shell_kick_home_empty',
        const [],
        (slug) async => KickChannelStatus(slug: slug),
      );
    });

    testWidgets('Kick home, Kick unreachable', (tester) async {
      await kickHome(tester, 'shell_kick_home_unreachable', [
        KickFollow(slug: 'streamer1', name: 'Streamer One'),
      ], (slug) async => throw Exception('offline'));
    });

    testWidgets('Follow pill', (tester) async {
      await _shot(
        tester,
        'shell_kick_follow_button',
        const KickFollowButton(channel: 'xqc'),
        size: const Size(200, 80),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(FakePreferencesStore()),
        ],
      );
    });

    testWidgets('Following pill', (tester) async {
      await _shot(
        tester,
        'shell_kick_following_button',
        const KickFollowButton(channel: 'xqc'),
        size: const Size(200, 80),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(
            FakePreferencesStore({
              PreferenceKeys.kickFollows: KickFollow.encodeList([
                KickFollow(slug: 'xqc', name: 'xQc'),
              ]),
            }),
          ),
        ],
      );
    });
  });

  group('SearchView', () {
    const videos = [
      FeedVideo(
        id: 'a1',
        title: 'Never Gonna Give You Up (Official Music Video)',
        channelId: 'c1',
        channelTitle: 'Rick Astley',
        duration: Duration(minutes: 3, seconds: 33),
        viewCount: 1500000000,
      ),
      FeedVideo(
        id: 'a2',
        title: 'lofi hip hop radio - beats to relax/study to',
        channelId: 'c2',
        channelTitle: 'Lofi Girl',
        isLive: true,
        viewCount: 32000,
      ),
      FeedVideo(
        id: 'a3',
        title:
            'A very long title that has to wrap onto a second line and then '
            'be cut off with an ellipsis somewhere past it',
        channelId: 'c3',
        channelTitle: 'A Channel With A Fairly Long Name Indeed',
        duration: Duration(hours: 1, minutes: 2, seconds: 3),
        viewCount: 421,
      ),
      FeedVideo(
        id: 'a4',
        title: 'No metadata yet',
        channelId: 'c4',
        channelTitle: 'Plain',
      ),
    ];

    List<Override> results(Future<List<FeedVideo>> Function() answer) => [
      searchProvider.overrideWith((ref, query) => answer()),
      cardAvatarProvider.overrideWith((_, _) async => null),
      // a4 only on YouTube's side (watched elsewhere).
      youtubeProgressProvider.overrideWith((_) async => const {'a4': 0.7}),
      // a1 part-way, a2 finished.
      sharedPreferencesProvider.overrideWithValue(
        FakePreferencesStore({
          PreferenceKeys.watchProgress:
              '{"a1":[240000,600000,1],"a2":[598000,600000,1]}',
        }),
      ),
    ];

    testWidgets('results grid', (tester) async {
      await _shot(
        tester,
        'shell_search_results',
        SearchView(query: 'lofi', onOpenVideo: (_) {}),
        size: const Size(1100, 660),
        alignment: Alignment.topLeft,
        overrides: results(() async => videos),
      );
    });

    testWidgets('results, one column', (tester) async {
      await _shot(
        tester,
        'shell_search_results_narrow',
        SearchView(query: 'lofi', onOpenVideo: (_) {}),
        size: const Size(380, 760),
        alignment: Alignment.topLeft,
        overrides: results(() async => videos.take(2).toList()),
      );
    });

    testWidgets('no results', (tester) async {
      await _shot(
        tester,
        'shell_search_empty',
        SearchView(query: 'qqqqzzzz', onOpenVideo: (_) {}),
        size: const Size(600, 400),
        overrides: results(() async => const []),
      );
    });

    testWidgets('loading', (tester) async {
      await _shot(
        tester,
        'shell_search_loading',
        SearchView(query: 'lofi', onOpenVideo: (_) {}),
        size: const Size(600, 400),
        settle: false,
        overrides: results(() => Future.delayed(const Duration(hours: 1))),
      );
    });
  });
}
