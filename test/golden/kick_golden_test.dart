@Tags(['golden'])
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/data/repositories/kick_tracker_repository.dart';
import 'package:viewmux/domain/models/kick_channel_about.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/domain/models/kick_gamification.dart';
import 'package:viewmux/domain/models/kick_rewards.dart';
import 'package:viewmux/domain/models/kick_video.dart';
import 'package:viewmux/ui/kick/kick_about_section.dart';
import 'package:viewmux/ui/kick/kick_channel_body.dart';
import 'package:viewmux/ui/kick/kick_channel_header.dart';
import 'package:viewmux/ui/kick/kick_data.dart';
import 'package:viewmux/ui/kick/kick_live_card.dart';
import 'package:viewmux/ui/kick/kick_logo.dart';
import 'package:viewmux/ui/kick/kick_offline_stage.dart';
import 'package:viewmux/ui/kick/kick_sidebar.dart';
import 'package:viewmux/ui/kick/kick_tracker_controller.dart';
import 'package:viewmux/ui/kick/kick_tracker_section.dart';
import 'package:viewmux/ui/kick/kick_video_card.dart';
import 'package:viewmux/ui/kick/kick_videos_section.dart';
import 'package:viewmux/ui/kick/rewards/kick_rewards_controller.dart';
import 'package:viewmux/ui/kick/rewards/kick_rewards_widgets.dart';

import 'golden_harness.dart';

// A fixed "now" for the tracker: 2026-11-30 12:00 UTC.
const _to = 1796040000;
const _day = 86400;

final class _FakeTracker implements KickTrackerTransport {
  _FakeTracker({this.failWith});
  final int? failWith;

  String _iso(int sec) => DateTime.fromMillisecondsSinceEpoch(
    sec * 1000,
    isUtc: true,
  ).toIso8601String();

  Map<String, Object?> _stream(int id, int ago, double avg, int peak) => {
    'id': id,
    'started_at': _iso(_to - ago * _day),
    'airtime_s': 7200,
    'avg_viewers': avg,
    'peak_viewers': peak,
    'hours_watched': avg * 2,
    'messages': 5000,
    'unique_chatters': 250,
    'excluded': false,
  };

  @override
  Future<KickTrackerReply> get(String path) async {
    if (failWith != null) return (status: failWith!, body: null);
    if (path == 'channels/xqc') {
      return (
        status: 200,
        body: {
          'slug': 'xqc',
          'access': 'full',
          'live': false,
          'tracked_since': _iso(_to - 200 * _day),
          'scopes': ['channels', 'live', 'viewers', 'chat'],
        },
      );
    }
    if (path.startsWith('channels/xqc/streams')) {
      return (
        status: 200,
        body: {
          'from': _to - 90 * _day,
          'to': _to,
          'streams': [
            _stream(105, 1, 520, 900),
            _stream(104, 5, 480, 800),
            _stream(103, 12, 450, 760),
            _stream(102, 35, 400, 700),
            _stream(101, 50, 380, 650),
          ],
        },
      );
    }
    if (path == 'channels/xqc/now') {
      return (status: 200, body: {'slug': 'xqc', 'live': false});
    }
    return (status: 404, body: null);
  }
}

Future<void> _openTracker(WidgetTester tester) async {
  await tester.tap(find.text('Channel stats'));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// [expectGolden] with a step between pumping and comparing, for widgets that
/// need a tap first. The shared harness has no such hook.
Future<void> _goldenAfterTap(
  WidgetTester tester,
  String name,
  Widget child, {
  required Size size,
  required List<Override> overrides,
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
          body: Align(alignment: Alignment.topCenter, child: child),
        ),
      ),
    ),
  );
  await _openTracker(tester);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );
}

final class _FixedRewards extends KickRewardsController {
  _FixedRewards(this._fixed);
  final KickRewardsState _fixed;

  @override
  KickRewardsState build() => _fixed;
}

const _live = KickLiveSession(
  title: 'Factorio all night, no sleep until the megabase is done',
  viewerCount: 12500,
  category: 'Factorio',
  language: 'English',
  tags: ['Strategy', 'Automation'],
);

final _video = KickVideo(
  uuid: 'u1',
  title: 'Megabase day 12: trains everywhere',
  channel: 'xqc',
  channelName: 'xQc',
  duration: const Duration(hours: 9, minutes: 50, seconds: 43),
  views: 36429,
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('KickLogo, wordmark and compact', (tester) async {
    await expectGolden(
      tester,
      'kick_logo',
      const Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 24,
          children: [KickLogo(), KickLogo(compact: true)],
        ),
      ),
      size: const Size(240, 80),
    );
  });

  testWidgets('KickLiveCard, live and live without details', (tester) async {
    await expectGolden(
      tester,
      'kick_live_card',
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            SizedBox(
              width: 280,
              child: KickLiveCard(
                status: const KickChannelStatus(
                  slug: 'xqc',
                  name: 'xQc',
                  live: _live,
                ),
                onOpen: () {},
              ),
            ),
            SizedBox(
              width: 280,
              child: KickLiveCard(
                status: const KickChannelStatus(
                  slug: 'quiet',
                  name: 'Quiet Streamer',
                  live: KickLiveSession(),
                ),
                onOpen: () {},
              ),
            ),
          ],
        ),
      ),
      size: const Size(640, 280),
      alignment: Alignment.topLeft,
    );
  });

  testWidgets('KickVideoCard, plain and now playing', (tester) async {
    await expectGolden(
      tester,
      'kick_video_card',
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            SizedBox(
              width: 280,
              child: KickVideoCard(video: _video, onOpen: () {}),
            ),
            SizedBox(
              width: 280,
              child: KickVideoCard(video: _video, current: true, onOpen: () {}),
            ),
          ],
        ),
      ),
      size: const Size(640, 280),
      alignment: Alignment.topLeft,
    );
  });

  testWidgets('KickOfflineStage, offline and live', (tester) async {
    await expectGolden(
      tester,
      'kick_offline_stage',
      Row(
        children: [
          Expanded(
            child: KickOfflineStage(
              name: 'xQc',
              live: false,
              onWatchLive: () {},
            ),
          ),
          Expanded(
            child: KickOfflineStage(
              name: 'xQc',
              live: true,
              onWatchLive: () {},
            ),
          ),
        ],
      ),
      size: const Size(640, 220),
    );
  });

  KickSidebar sidebar({
    bool expanded = true,
    bool loading = false,
    List<KickChannelStatus> followed = const [],
    List<KickChannelStatus> recommended = const [],
  }) => KickSidebar(
    expanded: expanded,
    followed: followed,
    recommended: recommended,
    followedHeading: 'VIEWMUX FOLLOWS',
    emptyFollowedLabel: 'No follows yet',
    currentSlug: 'xqc',
    loadingFollowed: loading,
    onHome: () {},
    onSelect: (_) {},
  );

  const followed = [
    KickChannelStatus(slug: 'xqc', name: 'xQc', live: _live),
    KickChannelStatus(
      slug: 'liv',
      name: 'Live Follow',
      live: KickLiveSession(category: 'IRL', viewerCount: 321),
    ),
    KickChannelStatus(slug: 'off', name: 'Offline Follow'),
  ];
  const recommended = [
    KickChannelStatus(
      slug: 'other',
      name: 'Suggested',
      live: KickLiveSession(category: 'Music'),
    ),
  ];

  testWidgets('KickSidebar, expanded, collapsed, empty and loading', (
    tester,
  ) async {
    await expectGolden(
      tester,
      'kick_sidebar',
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 256,
            child: sidebar(followed: followed, recommended: recommended),
          ),
          SizedBox(
            width: 56,
            child: sidebar(
              expanded: false,
              followed: followed,
              recommended: recommended,
            ),
          ),
          SizedBox(width: 256, child: sidebar()),
          SizedBox(width: 256, child: sidebar(loading: true)),
        ],
      ),
      size: const Size(840, 400),
      settle: false,
      alignment: Alignment.topLeft,
    );
  });

  Widget header({
    bool live = true,
    String? subtitle,
    String title = 'Fallback',
  }) => KickChannelHeader(
    slug: 'xqc',
    name: 'xQc',
    title: title,
    live: live,
    subtitle: subtitle,
    actions: [
      FilledButton(onPressed: () {}, child: const Text('Follow')),
      FilledButton(onPressed: () {}, child: const Text('Gift Subs')),
      FilledButton(onPressed: () {}, child: const Text('Subscribe')),
    ],
  );

  testWidgets('KickChannelHeader, live verified', (tester) async {
    await expectGolden(
      tester,
      'kick_channel_header_live',
      Padding(padding: const EdgeInsets.all(16), child: header()),
      size: const Size(900, 240),
      overrides: [
        kickLiveStatusProvider('xqc').overrideWith(
          (ref) => Stream.value(
            const KickChannelStatus(
              slug: 'xqc',
              name: 'xQc',
              verified: true,
              live: _live,
            ),
          ),
        ),
      ],
    );
  });

  testWidgets('KickChannelHeader, narrow and mid widths', (tester) async {
    await expectGolden(
      tester,
      'kick_channel_header_narrow',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          SizedBox(
            width: 360,
            child: header(
              title:
                  'A very long stream title that must wrap onto a second line',
            ),
          ),
          SizedBox(
            width: 740,
            child: header(
              title:
                  'A very long stream title that must wrap onto a second line',
            ),
          ),
        ],
      ),
      size: const Size(760, 620),
      alignment: Alignment.topLeft,
      overrides: [
        kickLiveStatusProvider('xqc').overrideWith(
          (ref) => Stream.value(
            const KickChannelStatus(
              slug: 'xqc',
              name: 'xQc',
              verified: true,
              live: _live,
            ),
          ),
        ),
      ],
    );
  });

  testWidgets('KickChannelHeader, offline and past broadcast', (tester) async {
    await expectGolden(
      tester,
      'kick_channel_header_offline',
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            header(live: false, subtitle: 'Offline'),
            header(
              live: false,
              subtitle: 'Past broadcast',
              title: 'Megabase day 12: trains everywhere',
            ),
          ],
        ),
      ),
      size: const Size(900, 340),
      overrides: [
        kickLiveStatusProvider('xqc').overrideWith(
          (ref) => Stream.value(const KickChannelStatus(slug: 'xqc')),
        ),
      ],
    );
  });

  final about = KickChannelAbout(
    bio: 'Variety streamer. Mondays are for factories.',
    followers: 12300,
    socials: [
      KickSocial(
        KickSocialNetwork.instagram,
        'xqc',
        Uri.parse('https://instagram.com/xqc'),
      ),
      KickSocial(
        KickSocialNetwork.discord,
        'xqcow',
        Uri.parse('https://discord.gg/xqcow'),
      ),
    ],
    cards: [
      KickChannelCard(title: 'Donate', description: 'Support the stream'),
      KickChannelCard(title: 'Merch'),
    ],
  );

  testWidgets('KickAboutSection, full, bio only and loading', (tester) async {
    Widget section() => KickAboutSection(
      channel: 'xqc',
      fallbackBio: 'Fallback bio from the status call.',
      onOpenLink: (_) {},
    );
    await expectGolden(
      tester,
      'kick_about_section_full',
      Padding(padding: const EdgeInsets.all(16), child: section()),
      size: const Size(700, 360),
      alignment: Alignment.topLeft,
      overrides: [
        kickChannelAboutProvider('xqc').overrideWith((ref) async => about),
      ],
    );
  });

  testWidgets('KickAboutSection, empty bio', (tester) async {
    await expectGolden(
      tester,
      'kick_about_section_empty',
      Padding(
        padding: const EdgeInsets.all(16),
        child: KickAboutSection(
          channel: 'xqc',
          fallbackBio: null,
          onOpenLink: (_) {},
        ),
      ),
      size: const Size(700, 160),
      alignment: Alignment.topLeft,
      overrides: [
        kickChannelAboutProvider('xqc')
            .overrideWith((ref) async => const KickChannelAbout()),
      ],
    );
  });

  Widget videos() => Padding(
    padding: const EdgeInsets.all(16),
    child: KickVideosSection(channel: 'xqc', currentUuid: 'u2', onOpen: (_) {}),
  );

  testWidgets('KickVideosSection, loaded', (tester) async {
    await expectGolden(
      tester,
      'kick_videos_section_loaded',
      videos(),
      size: const Size(1000, 340),
      alignment: Alignment.topLeft,
      overrides: [
        kickChannelVideosProvider('xqc').overrideWith(
          (ref) async => [
            _video,
            KickVideo(
              uuid: 'u2',
              title: 'Now playing broadcast',
              channel: 'xqc',
              channelName: 'xQc',
              duration: const Duration(minutes: 42, seconds: 5),
              views: 1200,
            ),
            const KickVideo(uuid: 'u3', title: 'Untitled broadcast'),
            const KickVideo(uuid: 'u4', title: 'Fourth, not shown'),
          ],
        ),
      ],
    );
  });

  testWidgets('KickVideosSection, empty', (tester) async {
    await expectGolden(
      tester,
      'kick_videos_section_empty',
      videos(),
      size: const Size(500, 160),
      alignment: Alignment.topLeft,
      overrides: [
        kickChannelVideosProvider('xqc').overrideWith((ref) async => const []),
      ],
    );
  });

  testWidgets('KickVideosSection, error', (tester) async {
    await expectGolden(
      tester,
      'kick_videos_section_error',
      videos(),
      size: const Size(500, 160),
      alignment: Alignment.topLeft,
      overrides: [
        kickChannelVideosProvider('xqc').overrideWith(
          (ref) => Future<List<KickVideo>>.error('Kick could not be reached.'),
        ),
      ],
    );
  });

  testWidgets('KickVideosSection, loading', (tester) async {
    await expectGolden(
      tester,
      'kick_videos_section_loading',
      videos(),
      size: const Size(500, 180),
      alignment: Alignment.topLeft,
      settle: false,
      overrides: [
        kickChannelVideosProvider('xqc')
            .overrideWith((ref) => Completer<List<KickVideo>>().future),
      ],
    );
  });

  Widget slab(String label, Color color) => ColoredBox(
    color: color,
    child: Center(child: Text(label)),
  );

  Widget body({
    required double width,
    bool chat = true,
    bool chatOpen = true,
  }) => SizedBox(
    width: width,
    height: 700,
    child: KickChannelBody(
      stage: slab('stage', Colors.black),
      header: const SizedBox(height: 60, child: Center(child: Text('header'))),
      stats: const SizedBox(height: 40, child: Center(child: Text('stats'))),
      about: const SizedBox(height: 80, child: Center(child: Text('about'))),
      chat: chat ? slab('chat', const Color(0xFF1E2A22)) : null,
      chatOpen: chatOpen,
      onOpenChat: () {},
      nav: sidebar(followed: followed, recommended: recommended),
      videos: const SizedBox(height: 60, child: Center(child: Text('videos'))),
    ),
  );

  testWidgets('KickChannelBody, wide with chat beside the stage', (
    tester,
  ) async {
    await expectGolden(
      tester,
      'kick_channel_body_wide',
      body(width: 1280),
      size: const Size(1280, 700),
    );
  });

  testWidgets('KickChannelBody, narrow with chat below', (tester) async {
    await expectGolden(
      tester,
      'kick_channel_body_narrow',
      body(width: 800),
      size: const Size(800, 700),
    );
  });

  testWidgets('KickChannelBody, chat closed shows Chat button', (tester) async {
    await expectGolden(
      tester,
      'kick_channel_body_chat_closed',
      body(width: 800, chatOpen: false),
      size: const Size(800, 700),
    );
  });

  testWidgets('KickTrackerSection, collapsed', (tester) async {
    await expectGolden(
      tester,
      'kick_tracker_collapsed',
      const KickTrackerSection(slug: 'xqc'),
      size: const Size(700, 90),
      overrides: [
        kickTrackerTransportProvider.overrideWithValue(_FakeTracker()),
        kickTrackerEnabledProvider.overrideWithValue(true),
      ],
    );
  });

  testWidgets('KickTrackerSection, expanded with stats', (tester) async {
    await _goldenAfterTap(
      tester,
      'kick_tracker_expanded',
      const KickTrackerSection(slug: 'xqc'),
      size: const Size(760, 900),
      overrides: [
        kickTrackerTransportProvider.overrideWithValue(_FakeTracker()),
        kickTrackerEnabledProvider.overrideWithValue(true),
      ],
    );
  });

  testWidgets('KickTrackerSection, expanded error', (tester) async {
    await _goldenAfterTap(
      tester,
      'kick_tracker_error',
      const KickTrackerSection(slug: 'xqc'),
      size: const Size(700, 300),
      overrides: [
        kickTrackerTransportProvider.overrideWithValue(
          _FakeTracker(failWith: 429),
        ),
        kickTrackerEnabledProvider.overrideWithValue(true),
      ],
    );
  });

  Future<void> panel(
    WidgetTester tester,
    String name,
    KickRewardsState state, {
    Size size = const Size(460, 420),
  }) => expectGolden(
    tester,
    name,
    const Padding(
      padding: EdgeInsets.all(16),
      child: SizedBox(width: 420, child: KickRewardsPanel()),
    ),
    size: size,
    alignment: Alignment.topCenter,
    settle: false,
    overrides: [kickRewardsProvider.overrideWith(() => _FixedRewards(state))],
  );

  testWidgets('KickRewardsPanel, signed out', (tester) async {
    await panel(
      tester,
      'kick_rewards_inactive',
      const KickRewardsState(active: false),
      size: const Size(460, 120),
    );
  });

  testWidgets('KickRewardsPanel, checking', (tester) async {
    await panel(
      tester,
      'kick_rewards_checking',
      const KickRewardsState(active: true),
      size: const Size(460, 200),
    );
  });

  testWidgets('KickRewardsPanel, error', (tester) async {
    await panel(
      tester,
      'kick_rewards_error',
      KickRewardsState(
        active: true,
        error: 'Could not reach Kick',
        checkedAt: DateTime.utc(2026, 11, 30, 12),
      ),
      size: const Size(460, 200),
    );
  });

  testWidgets('KickRewardsPanel, in progress, claimable and unknown', (
    tester,
  ) async {
    await panel(
      tester,
      'kick_rewards_challenges',
      KickRewardsState(
        active: true,
        level: const KickLevel(level: 42, progressXp: 100, xpToNextLevel: 200),
        challenges: const [
          KickChallenge(
            id: 'c1',
            status: KickChallengeStatus.inProgress,
            progress: 37,
            threshold: 60,
          ),
          KickChallenge(
            id: 'c2',
            status: KickChallengeStatus.claimable,
            name: 'Event case',
            featured: true,
          ),
          KickChallenge(id: 'c3', status: KickChallengeStatus.unknown),
        ],
        checkedAt: DateTime.utc(2026, 11, 30, 12),
      ),
      size: const Size(460, 520),
    );
  });

  testWidgets('KickRewardsPanel, claimed', (tester) async {
    await panel(
      tester,
      'kick_rewards_claimed',
      KickRewardsState(
        active: true,
        challenges: const [
          KickChallenge(id: 'c1', status: KickChallengeStatus.claimed),
        ],
        checkedAt: DateTime.utc(2026, 11, 30, 12),
      ),
      size: const Size(460, 300),
    );
  });
}
