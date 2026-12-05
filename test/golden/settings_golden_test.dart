@Tags(['golden'])
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/ui/settings/controllers/tool_update_state.dart';
import 'package:viewmux/ui/settings/controllers/yt_dlp_update_controller.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/domain/models/kick_account.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/data/services/yt_dlp_service.dart';
import 'package:viewmux/domain/models/video_comment.dart';
import 'package:viewmux/ui/auth/widgets/kick_session_token_dialog.dart';
import 'package:viewmux/ui/auth/widgets/kick_session_warning_dialog.dart';
import 'package:viewmux/ui/comments/controllers/comments_controller.dart';
import 'package:viewmux/ui/comments/widgets/comments_panel.dart';
import 'package:viewmux/ui/comments/widgets/comments_section.dart';
import 'package:viewmux/ui/settings/controllers/managed_browser_controller.dart';
import 'package:viewmux/ui/settings/widgets/account_section.dart';
import 'package:viewmux/ui/auth/controllers/youtube_account_controller.dart';
import 'package:viewmux/ui/settings/widgets/youtube_account_card.dart';
import 'package:viewmux/ui/settings/widgets/settings_view.dart';
import 'package:viewmux/data/repositories/comments_repository.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../support/fake_preferences_store.dart';
import 'golden_harness.dart';

// --- fixtures ---------------------------------------------------------------
// The controllers and services are final classes, so they can be neither
// subclassed nor faked; state is injected with overrideWithBuild instead.

final _never = Completer<void>().future;

const _kickToken = 'kick_session_0123456789abcdef';
final _kick = KickAccount(
  sessionToken: _kickToken,
  username: 'compte_ta3_aloo',
  connectedAt: DateTime.utc(2026, 11, 1),
);
const _browserBase = BrowserSetupState(canInstall: true, installed: false);

// Ages are relative to now so the "3d ago" labels never drift.
VideoComment _comment(
  String id,
  String author,
  String text,
  Duration age, {
  int likes = 0,
  int replies = 0,
}) => VideoComment(
  id: id,
  author: author,
  text: text,
  publishedAt: DateTime.now().subtract(age),
  likeCount: likes,
  replyCount: replies,
);

CommentPage _page({String? next}) => CommentPage(
  nextPageToken: next,
  comments: [
    _comment(
      '1',
      'Ada Lovelace',
      'The 4K60 stream finally plays without stalling. Great video!',
      const Duration(days: 3, hours: 1),
      likes: 1250,
      replies: 4,
    ),
    _comment(
      '2',
      'A very long channel name that should be cut off with an ellipsis',
      'First.',
      const Duration(hours: 5, minutes: 10),
      likes: 12,
      replies: 1,
    ),
    _comment(
      '3',
      'Grace Hopper',
      'Could you cover how the buffer window works? A multi line question '
          'that wraps onto a second and a third line to check the layout.',
      const Duration(days: 400),
    ),
  ],
);

List<Override> _settingsOverrides({
  Map<String, Object> prefs = const {},
  KickAccount? kick,
  bool kickLoading = false,
  BrowserSetupState browser = _browserBase,
  YoutubeAccount youtube = const YoutubeAccount(),
}) => [
  sharedPreferencesProvider.overrideWithValue(FakePreferencesStore(prefs)),
  // Any executable file will do; the row shows its path.
  ytDlpServiceProvider.overrideWithValue(YtDlpService(executable: '/bin/sh')),
  // Injected so the view never asks GitHub for the latest release.
  ytDlpUpdateProvider.overrideWithBuild(
    (ref, n) => const ToolUpdateState(
      phase: ToolUpdatePhase.upToDate,
      installed: '2026.11.23',
      latest: '2026.11.23',
    ),
  ),
  kickAuthProvider.overrideWithBuild(
    (ref, n) => kickLoading ? _never.then((_) => null) : kick,
  ),
  managedBrowserProvider.overrideWithBuild((ref, n) => browser),
  youtubeAccountProvider.overrideWithBuild((ref, n) => youtube),
];

List<Override> _commentsOverrides(FutureOr<CommentPage?> Function() build) => [
  commentsProvider.overrideWithBuild((ref, n) => build()),
];

/// Runs [act] with the container once the first frame is up, so a state that
/// needs a call (loading, a failed install) can be reached without a tap.
final class _Act extends StatefulWidget {
  const _Act(this.act);
  final void Function(BuildContext context, ProviderContainer container) act;
  @override
  State<_Act> createState() => _ActState();
}

class _ActState extends State<_Act> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.act(context, ProviderScope.containerOf(context));
      }
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A section lives in a CustomScrollView, as in the panel.
Widget _inScroll(Widget sliver) => SizedBox(
  width: 360,
  height: 420,
  child: CustomScrollView(slivers: [sliver]),
);

const _section = CommentsSection(videoId: 'abc');
void main() {
  const settingsSize = Size(820, 2250);

  Future<void> settings(
    WidgetTester tester,
    String name,
    List<Override> overrides,
  ) => expectGolden(
    tester,
    name,
    const SettingsView(),
    size: settingsSize,
    alignment: Alignment.topCenter,
    overrides: overrides,
  );

  testWidgets(
    'settings view, signed out',
    (t) => settings(t, 'settings_view_default', _settingsOverrides()),
  );

  testWidgets(
    'settings view, signed in, managed browser ready',
    (t) => settings(
      t,
      'settings_view_signed_in_managed_browser',
      _settingsOverrides(
        kick: _kick,
        youtube: const YoutubeAccount(signedIn: true),
        browser: const BrowserSetupState(canInstall: true, installed: true),
      ),
    ),
  );

  // --- account section ---

  Future<void> account(
    WidgetTester tester,
    String name,
    List<Override> overrides, {
    bool settle = true,
  }) => expectGolden(
    tester,
    name,
    const SizedBox(width: 640, child: AccountSection()),
    size: const Size(700, 480),
    alignment: Alignment.topLeft,
    settle: settle,
    overrides: overrides,
  );

  testWidgets(
    'account, signed out',
    (t) => account(t, 'settings_account_signed_out', _settingsOverrides()),
  );

  testWidgets(
    'account, signed in',
    (t) => account(
      t,
      'settings_account_signed_in',
      _settingsOverrides(kick: _kick),
    ),
  );

  testWidgets(
    'account, connecting',
    (t) => account(
      t,
      'settings_account_loading',
      _settingsOverrides(kickLoading: true),
      settle: false,
    ),
  );

  // --- YouTube account card ---

  Future<void> youtubeCard(
    WidgetTester tester,
    String name, {
    YoutubeAccount account = const YoutubeAccount(),
    BrowserSetupState browser = const BrowserSetupState(
      canInstall: true,
      installed: false,
    ),
    bool settle = true,
  }) => expectGolden(
    tester,
    name,
    const SizedBox(width: 640, child: YoutubeAccountCard()),
    size: const Size(700, 300),
    alignment: Alignment.topLeft,
    settle: settle,
    overrides: [
      managedBrowserProvider.overrideWithBuild((ref, n) => browser),
      youtubeAccountProvider.overrideWithBuild((ref, n) => account),
    ],
  );

  testWidgets(
    'youtube, not connected',
    (t) => youtubeCard(t, 'settings_youtube_not_connected'),
  );

  testWidgets(
    'youtube, cannot install the browser here',
    (t) => youtubeCard(
      t,
      'settings_youtube_cannot_install',
      browser: const BrowserSetupState(canInstall: false, installed: false),
    ),
  );

  testWidgets(
    'youtube, downloading the browser',
    (t) => youtubeCard(
      t,
      'settings_youtube_downloading',
      browser: const BrowserSetupState(
        canInstall: true,
        installed: false,
        busy: true,
        progress: 0.42,
      ),
      settle: false,
    ),
  );

  testWidgets(
    'youtube, reading the session',
    (t) => youtubeCard(
      t,
      'settings_youtube_reading',
      account: const YoutubeAccount(busy: true),
      browser: const BrowserSetupState(canInstall: true, installed: true),
    ),
  );

  testWidgets(
    'youtube, connected',
    (t) => youtubeCard(
      t,
      'settings_youtube_connected',
      account: const YoutubeAccount(signedIn: true),
      browser: const BrowserSetupState(canInstall: true, installed: true),
    ),
  );

  testWidgets(
    'youtube, connect failed',
    (t) => youtubeCard(
      t,
      'settings_youtube_error',
      account: const YoutubeAccount(
        error: 'No YouTube sign-in found in those cookies. Sign in to YouTube first.',
      ),
      browser: const BrowserSetupState(canInstall: true, installed: true),
    ),
  );

  // --- dialogs ---

  testWidgets(
    'kick session warning dialog',
    (t) => expectGolden(
      t,
      'settings_kick_session_warning_dialog',
      _Act((c, _) => showKickSessionWarningDialog(c)),
      size: const Size(900, 900),
      overrides: _settingsOverrides(),
    ),
  );

  testWidgets(
    'kick session token dialog, warning step',
    (t) => expectGolden(
      t,
      'settings_kick_session_token_dialog',
      _Act((c, _) => showKickSessionTokenDialog(c, _kickToken)),
      size: const Size(700, 500),
    ),
  );

  // --- comments ---

  Future<void> comments(
    WidgetTester tester,
    String name,
    List<Override> overrides, {
    Size size = const Size(400, 200),
    bool settle = true,
  }) => expectGolden(
    tester,
    name,
    _inScroll(_section),
    size: size,
    settle: settle,
    overrides: overrides,
  );

  testWidgets(
    'comments, not loaded',
    (t) => comments(
      t,
      'settings_comments_not_loaded',
      _commentsOverrides(() => null),
    ),
  );

  testWidgets(
    'comments, loading',
    (t) => comments(
      t,
      'settings_comments_loading',
      _commentsOverrides(() => _never.then((_) => _page())),
      settle: false,
    ),
  );

  testWidgets(
    'comments, data with more',
    (t) => comments(
      t,
      'settings_comments_data',
      _commentsOverrides(() async => _page(next: 'tok')),
      size: const Size(400, 440),
    ),
  );

  testWidgets(
    'comments, empty',
    (t) => comments(
      t,
      'settings_comments_empty',
      _commentsOverrides(() async => const CommentPage(comments: [])),
    ),
  );

  testWidgets(
    'comments, disabled by creator',
    (t) => comments(
      t,
      'settings_comments_disabled',
      _commentsOverrides(
        () async => throw const CommentsUnavailableException(
          'The creator has turned comments off for this video.',
        ),
      ),
    ),
  );

  testWidgets(
    'comments, error with retry',
    (t) => comments(
      t,
      'settings_comments_error',
      _commentsOverrides(() async => throw 'Could not reach YouTube.'),
    ),
  );

  testWidgets(
    'comments panel',
    (t) => expectGolden(
      t,
      'settings_comments_panel',
      const SizedBox(
        width: 360,
        height: 520,
        child: CommentsPanel(videoId: 'abc', tabId: 1),
      ),
      size: const Size(400, 560),
      overrides: _commentsOverrides(() async => _page()),
    ),
  );
}
