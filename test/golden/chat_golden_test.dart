@Tags(['golden'])
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/domain/models/channel_reward.dart';
import 'package:viewmux/domain/models/kick_account.dart';
import 'package:viewmux/domain/models/kick_chat.dart';
import 'package:viewmux/domain/models/kick_emote.dart';
import 'package:viewmux/ui/auth/controllers/kick_auth_controller.dart';
import 'package:viewmux/ui/chat/controllers/channel_points_controller.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_controller.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_state.dart';
import 'package:viewmux/ui/chat/widgets/channel_points.dart';
import 'package:viewmux/ui/chat/widgets/chat_composer.dart';
import 'package:viewmux/ui/chat/widgets/chat_look.dart';
import 'package:viewmux/ui/chat/widgets/chat_message_list.dart';
import 'package:viewmux/ui/chat/widgets/chat_moderation_log.dart';
import 'package:viewmux/ui/chat/widgets/chat_pills.dart';
import 'package:viewmux/ui/chat/widgets/chat_pin_banner.dart';
import 'package:viewmux/ui/chat/widgets/chat_rows.dart';
import 'package:viewmux/ui/chat/widgets/chat_user_card.dart';
import 'package:viewmux/ui/chat/widgets/kick_chat_panel.dart';
import 'package:viewmux/ui/chat/widgets/moderation_log_list.dart';

import 'golden_harness.dart';

/// A chat with no engine behind it: the state is whatever the test hands in.
class _FakeChat extends KickChatController {
  _FakeChat(super.tabId, this._initial);

  final KickChatState _initial;

  @override
  KickChatState build() => _initial;

  @override
  Future<void> open(String channel) async {}

  @override
  void closeUserCard() {}
}

class _SignedOut extends KickAuthController {
  @override
  Future<KickAccount?> build() async => null;
}

class _FakePoints implements ChannelPointsSource {
  _FakePoints({this.balanceFuture, this.rewardsFuture});

  final Future<int> Function()? balanceFuture;
  final Future<List<ChannelReward>> Function()? rewardsFuture;

  @override
  Future<int> balance(String slug) =>
      (balanceFuture ?? () => Future.value(1234))();

  @override
  Future<List<ChannelReward>> rewards(String slug) =>
      (rewardsFuture ?? () => Future.value(const <ChannelReward>[]))();

  @override
  Future<void> redeem(
    String slug,
    String rewardId, {
    required String transactionId,
    String? message,
  }) async {}
}

final _emotes = FutureProvider<List<KickEmoteSet>>((ref) async => const []);

ChatLook _look({
  ChatViewSettings settings = const ChatViewSettings(),
  bool tappable = true,
}) => ChatLook(
  settings: settings,
  isVerified: (part) => part.verified,
  onUserTap: tappable ? (_, _) {} : null,
);

const _badgeSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">'
    '<rect width="16" height="16" rx="3" fill="#53FC18"/></svg>';

Widget _onChatBg(Widget child) => ColoredBox(
  color: Colors.black,
  child: Padding(padding: const EdgeInsets.all(6), child: child),
);

List<ChatRow> _sampleRows() => const [
  ChatMessage(
    id: 'r1',
    msgId: 'm1',
    username: 'Ann',
    color: '#FF9D00',
    badges: [
      ChatBadge(key: 1, kind: 'moderator', title: 'Moderator', svg: _badgeSvg),
    ],
    parts: [ChatTextPart('hello everyone, good stream today')],
  ),
  ChatMessage(
    id: 'r2',
    msgId: 'm2',
    username: 'bob_42',
    color: '#3EA6FF',
    parts: [
      ChatTextPart('thanks '),
      ChatMentionPart(name: 'Ann', key: 'ann', verified: true),
      ChatTextPart(' see you soon'),
    ],
    mentionsMe: true,
  ),
  ChatMessage(
    id: 'r3',
    msgId: 'm3',
    username: 'carol',
    color: '#C85CFF',
    parts: [ChatTextPart('agreed!')],
    reply: ChatReply(
      username: 'bob_42',
      parts: [ChatTextPart('best moment of the week')],
    ),
    repeats: 3,
  ),
  ChatMessage(
    id: 'r4',
    msgId: 'm4',
    username: 'dave',
    color: '#FF6B6B',
    parts: [ChatTextPart('this message was removed')],
    deleted: 'banned',
  ),
];

void main() {
  group('chat rows', () {
    testWidgets('messages: plain, badge, mention, reply, repeat, deleted', (
      tester,
    ) async {
      await expectGolden(
        tester,
        'chat_rows_messages',
        _onChatBg(
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in _sampleRows())
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: ChatRowView(row, look: _look()),
                ),
            ],
          ),
        ),
        size: const Size(380, 200),
      );
    });

    testWidgets('message with emote fallback and larger font', (tester) async {
      // No network in tests: the image fails and the emote's name is drawn.
      await expectGolden(
        tester,
        'chat_rows_emote_fallback',
        _onChatBg(
          ChatMessageRow(
            const ChatMessage(
              id: 'e1',
              msgId: 'me1',
              username: 'emma',
              color: '#53fc18',
              parts: [
                ChatTextPart('lol '),
                ChatEmotePart(
                  id: '1',
                  name: 'KEKW',
                  url: 'https://example.invalid/e.png',
                  count: 4,
                ),
              ],
            ),
            look: _look(settings: const ChatViewSettings(fontSize: 16)),
          ),
        ),
        size: const Size(380, 70),
      );
    });

    testWidgets('lines and cards', (tester) async {
      final look = _look();
      final rows = const <ChatRow>[
        ChatLine(
          id: 'l1',
          style: ChatLineStyle.system,
          segs: [ChatTextSeg('Connected to chat')],
        ),
        ChatLine(
          id: 'l2',
          style: ChatLineStyle.system,
          error: true,
          segs: [ChatTextSeg('Could not join this channel')],
        ),
        ChatLine(
          id: 'l3',
          style: ChatLineStyle.mod,
          icon: '🔨',
          segs: [
            ChatUserSeg('troll'),
            ChatTextSeg(' was banned by '),
            ChatUserSeg('modAnn'),
          ],
        ),
        ChatCard(
          id: 'c1',
          card: 'sub',
          icon: '⭐',
          head: [ChatUserSeg('fan1'), ChatTextSeg(' subscribed')],
          detail: [ChatCountSeg(n: 3, unit: 'month', units: 'months')],
        ),
        ChatCard(
          id: 'c2',
          card: 'gift',
          icon: '🎁',
          head: [ChatUserSeg('gifter'), ChatTextSeg(' gifted subs')],
          detail: [ChatCountSeg(n: 1204, unit: 'sub', units: 'subs')],
        ),
        ChatCard(
          id: 'c3',
          card: 'kicks',
          icon: '💚',
          head: [ChatUserSeg('kicker'), ChatTextSeg(' sent Kicks')],
          detail: [ChatCountSeg(n: 500, unit: 'Kick', units: 'Kicks')],
        ),
        ChatCard(
          id: 'c4',
          card: 'reward',
          icon: '🏆',
          head: [ChatUserSeg('viewer'), ChatTextSeg(' redeemed Hydrate')],
        ),
        ChatCard(
          id: 'c5',
          card: 'host',
          icon: '📡',
          head: [ChatUserSeg('friend'), ChatTextSeg(' is hosting')],
          detail: [ChatCountSeg(n: 1, unit: 'viewer', units: 'viewers')],
        ),
      ];
      await expectGolden(
        tester,
        'chat_rows_lines_cards',
        _onChatBg(
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: ChatRowView(row, look: look),
                ),
            ],
          ),
        ),
        size: const Size(380, 340),
      );
    });

    testWidgets('names are plain text when user cards are off', (tester) async {
      await expectGolden(
        tester,
        'chat_rows_cards_off',
        _onChatBg(
          ChatMessageRow(
            _sampleRows()[1] as ChatMessage,
            look: _look(tappable: false),
          ),
        ),
        size: const Size(380, 50),
      );
    });
  });

  group('pills', () {
    testWidgets('hold and status pills', (tester) async {
      await expectGolden(
        tester,
        'chat_pills',
        _onChatBg(
          Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              ChatHoldPill(unseen: 0, onPressed: () {}),
              ChatHoldPill(unseen: 1, onPressed: () {}),
              ChatHoldPill(unseen: 42, onPressed: () {}),
              ChatHoldPill(unseen: 1500, onPressed: () {}),
              const ChatStatusPill(
                ChatStatus(state: ChatConnection.ok, text: 'Connected'),
              ),
              const ChatStatusPill(
                ChatStatus(
                  state: ChatConnection.reconnecting,
                  text: 'Reconnecting...',
                  level: 'warn',
                ),
              ),
              const ChatStatusPill(
                ChatStatus(
                  state: ChatConnection.offline,
                  text: 'Channel is offline',
                  level: 'offline',
                ),
              ),
            ],
          ),
        ),
        size: const Size(300, 330),
      );
    });
  });

  group('pin banner', () {
    final pin = const ChatPin(
      color: '#FF9D00',
      username: 'Ann',
      parts: [ChatTextPart('Welcome! Be kind in chat and have fun.')],
      by: 'modBob',
    );

    testWidgets('expanded', (tester) async {
      await expectGolden(
        tester,
        'chat_pin_banner_expanded',
        ChatPinBanner(
          pin: pin,
          collapsed: false,
          onCollapsed: (_) {},
          look: _look(),
        ),
        size: const Size(380, 80),
      );
    });

    testWidgets('collapsed', (tester) async {
      await expectGolden(
        tester,
        'chat_pin_banner_collapsed',
        ChatPinBanner(
          pin: pin,
          collapsed: true,
          onCollapsed: (_) {},
          look: _look(),
        ),
        size: const Size(380, 50),
      );
    });
  });

  group('user card', () {
    final look = _look();
    const full = KickUserCard(
      username: 'Ann',
      followers: 12345,
      verified: true,
      isModerator: true,
      createdAt: '2023-01-02T12:00:00Z',
      followingSince: '2024-03-04T12:00:00Z',
      subscribedFor: 7,
      badges: [
        ChatBadge(
          key: 1,
          kind: 'moderator',
          title: 'Moderator',
          svg: _badgeSvg,
        ),
      ],
    );

    testWidgets('loaded', (tester) async {
      await expectGolden(
        tester,
        'chat_user_card_loaded',
        SizedBox(
          width: 320,
          child: ChatUserCardView(
            card: OpenUserCard(
              username: 'Ann',
              card: full,
              loading: false,
              count: 6,
              history: const [
                ChatHistoryEntry(text: 'hello everyone'),
                ChatHistoryEntry(text: 'good stream'),
              ],
            ),
            look: look,
            onClose: () {},
          ),
        ),
        size: const Size(340, 420),
      );
    });

    testWidgets('loading', (tester) async {
      await expectGolden(
        tester,
        'chat_user_card_loading',
        SizedBox(
          width: 320,
          child: ChatUserCardView(
            card: const OpenUserCard(username: 'Ann'),
            look: look,
            onClose: () {},
          ),
        ),
        size: const Size(340, 140),
      );
    });

    testWidgets('errors', (tester) async {
      await expectGolden(
        tester,
        'chat_user_card_errors',
        SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              ChatUserCardView(
                card: const OpenUserCard(
                  username: 'ghost',
                  loading: false,
                  error: UserCardError.notFound,
                ),
                look: look,
                onClose: () {},
              ),
              ChatUserCardView(
                card: const OpenUserCard(
                  username: 'ann',
                  loading: false,
                  error: UserCardError.unavailable,
                ),
                look: look,
                onClose: () {},
              ),
            ],
          ),
        ),
        size: const Size(340, 330),
      );
    });

    testWidgets('layer anchored near a click', (tester) async {
      await expectGolden(
        tester,
        'chat_user_card_layer',
        SizedBox(
          width: 380,
          height: 420,
          child: ColoredBox(
            color: Colors.black,
            child: ChatUserCardLayer(
              card: const OpenUserCard(
                username: 'Ann',
                card: KickUserCard(username: 'Ann', followers: 1),
                loading: false,
                count: 1,
              ),
              anchor: const Offset(60, 40),
              look: look,
              onClose: () {},
            ),
          ),
        ),
        size: const Size(380, 420),
      );
    });
  });

  group('composer', () {
    Widget composer({required bool signedIn, Widget? accessory}) => SizedBox(
      width: 380,
      child: ChatComposer(
        signedIn: signedIn,
        emotes: _emotes,
        onSend: (_) async => null,
        accessory: accessory,
      ),
    );

    testWidgets('signed out', (tester) async {
      await expectGolden(
        tester,
        'chat_composer_signed_out',
        composer(signedIn: false),
        size: const Size(400, 80),
      );
    });

    testWidgets('signed in with points pill', (tester) async {
      await expectGolden(
        tester,
        'chat_composer_signed_in',
        composer(
          signedIn: true,
          accessory: const ChannelPointsPill(channel: 'chan'),
        ),
        size: const Size(400, 80),
        overrides: [
          channelPointsSourceProvider.overrideWithValue(_FakePoints()),
        ],
      );
    });
  });

  group('channel points', () {
    testWidgets('pill: balance, loading, error', (tester) async {
      final never = Completer<int>();
      addTearDown(() {
        if (!never.isCompleted) never.complete(0);
      });
      Widget pill(String channel) => ChannelPointsPill(channel: channel);
      // One source per channel slug, so each pill sees its own state.
      final source = _PerChannel({
        'ok': _FakePoints(balanceFuture: () => Future.value(1234)),
        'slow': _FakePoints(balanceFuture: () => never.future),
        'bad': _FakePoints(
          balanceFuture: () =>
              Future<int>.error(const ChannelPointsException('x')),
        ),
      });
      await expectGolden(
        tester,
        'chat_points_pill',
        _onChatBg(
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [pill('ok'), pill('slow'), pill('bad')],
          ),
        ),
        size: const Size(300, 70),
        overrides: [channelPointsSourceProvider.overrideWithValue(source)],
        settle: false,
      );
    });

    const rewards = [
      ChannelReward(
        id: 'a',
        title: 'Hydrate',
        cost: 100,
        description: 'Take a sip of water',
        color: '#53FC18',
      ),
      ChannelReward(
        id: 'b',
        title: 'Song request',
        cost: 5000,
        description: 'Pick the next song',
        color: '#C85CFF',
        inputRequired: true,
        prompt: 'Which song?',
      ),
      ChannelReward(
        id: 'c',
        title: 'Paused reward',
        cost: 50,
        isPaused: true,
        color: '#FFB648',
      ),
    ];

    Future<void> sheet(
      WidgetTester tester,
      String name,
      ChannelPointsSource source, {
      bool settle = true,
    }) => expectGolden(
      tester,
      name,
      const ChannelRewardsSheet(channel: 'chan'),
      size: const Size(420, 480),
      alignment: Alignment.bottomCenter,
      overrides: [channelPointsSourceProvider.overrideWithValue(source)],
      settle: settle,
    );

    testWidgets('sheet with rewards', (tester) async {
      await sheet(
        tester,
        'chat_points_sheet_rewards',
        _FakePoints(
          balanceFuture: () => Future.value(1234),
          rewardsFuture: () => Future.value(rewards),
        ),
      );
    });

    testWidgets('sheet empty', (tester) async {
      await sheet(tester, 'chat_points_sheet_empty', _FakePoints());
    });

    testWidgets('sheet error', (tester) async {
      await sheet(
        tester,
        'chat_points_sheet_error',
        _FakePoints(rewardsFuture: () => Future.error(StateError('x'))),
      );
    });

    testWidgets('sheet loading', (tester) async {
      final never = Completer<List<ChannelReward>>();
      await sheet(
        tester,
        'chat_points_sheet_loading',
        _FakePoints(rewardsFuture: () => never.future),
        settle: false,
      );
    });
  });

  group('message list', () {
    Future<void> list(WidgetTester tester, String name, KickChatState state) =>
        expectGolden(
          tester,
          name,
          ColoredBox(
            color: Colors.black,
            child: const SizedBox(
              width: 380,
              height: 280,
              child: ChatMessageList(tabId: 1),
            ),
          ),
          size: const Size(380, 280),
          overrides: [
            kickChatProvider(1).overrideWith(() => _FakeChat(1, state)),
          ],
        );

    testWidgets('following the newest messages', (tester) async {
      await list(
        tester,
        'chat_list_following',
        KickChatState(
          rows: _sampleRows(),
          status: const ChatStatus(state: ChatConnection.ok, text: 'Connected'),
        ),
      );
    });

    testWidgets('held with the jump pill', (tester) async {
      await list(
        tester,
        'chat_list_held',
        KickChatState(
          rows: [..._sampleRows(), ..._sampleRows().map(_renamed)],
          held: true,
          heldBack: 4,
          unseen: 4,
        ),
      );
    });

    testWidgets('empty, connecting', (tester) async {
      await list(
        tester,
        'chat_list_connecting',
        const KickChatState(
          status: ChatStatus(
            state: ChatConnection.connecting,
            text: 'Connecting...',
            level: 'warn',
          ),
        ),
      );
    });
  });

  group('moderation log', () {
    testWidgets('empty', (tester) async {
      await expectGolden(
        tester,
        'chat_modlog_empty',
        const SizedBox(
          width: 380,
          height: 160,
          child: ModerationLogList(entries: []),
        ),
        size: const Size(380, 160),
      );
    });

    testWidgets('entries via the tab chat state', (tester) async {
      // Local (not UTC) times, so the clock reads the same in any zone.
      final at = DateTime(2026, 10, 1, 12, 30);
      await expectGolden(
        tester,
        'chat_modlog_entries',
        const SizedBox(
          width: 380,
          height: 420,
          child: ChatModerationLog(tabId: 1),
        ),
        size: const Size(380, 420),
        overrides: [
          kickChatProvider(1).overrideWith(
            () => _FakeChat(
              1,
              KickChatState(
                modLog: [
                  ModLogEntry(
                    at: at,
                    action: ModAction.banned,
                    target: 'troll',
                    moderator: 'modAnn',
                  ),
                  ModLogEntry(
                    at: at,
                    action: ModAction.timedOut,
                    target: 'spammer',
                    duration: '10 minutes',
                  ),
                  ModLogEntry(
                    at: at,
                    action: ModAction.deleted,
                    target: 'rude',
                    text: 'a deleted message with some words in it',
                  ),
                  ModLogEntry(
                    at: at,
                    action: ModAction.unbanned,
                    target: 'sorry',
                  ),
                  ModLogEntry(
                    at: at,
                    action: ModAction.timeoutLifted,
                    target: 'back',
                  ),
                  ModLogEntry(at: at, action: ModAction.chatCleared),
                ],
              ),
            ),
          ),
        ],
      );
    });
  });

  group('panel', () {
    Future<void> panel(WidgetTester tester, String name, KickChatState state) =>
        expectGolden(
          tester,
          name,
          KickChatPanel(channel: 'chan', tabId: 1, onClose: () {}),
          size: const Size(380, 640),
          overrides: [
            kickChatProvider(1).overrideWith(() => _FakeChat(1, state)),
            kickAuthProvider.overrideWith(_SignedOut.new),
            kickEmotesProvider('chan').overrideWith((ref) async => const []),
            channelPointsSourceProvider.overrideWithValue(null),
          ],
        );

    testWidgets('chat with a pinned message', (tester) async {
      await panel(
        tester,
        'chat_panel_pinned',
        KickChatState(
          channel: 'chan',
          rows: _sampleRows(),
          pin: const ChatPin(
            color: '#FF9D00',
            username: 'Ann',
            parts: [ChatTextPart('Be kind in chat.')],
            by: 'modBob',
          ),
        ),
      );
    });

    testWidgets('protocol failure', (tester) async {
      await panel(
        tester,
        'chat_panel_failure',
        const KickChatState(
          failure: 'The chat core speaks protocol 2; this build draws 1.',
        ),
      );
    });
  });
}

ChatRow _renamed(ChatRow row) => switch (row) {
  ChatMessage m => ChatMessage(
    id: '${m.id}b',
    msgId: '${m.msgId}b',
    username: m.username,
    color: m.color,
    parts: m.parts,
    reply: m.reply,
    mentionsMe: m.mentionsMe,
    repeats: m.repeats,
    deleted: m.deleted,
    badges: m.badges,
  ),
  _ => row,
};

class _PerChannel implements ChannelPointsSource {
  _PerChannel(this._by);

  final Map<String, ChannelPointsSource> _by;

  @override
  Future<int> balance(String slug) => _by[slug]!.balance(slug);

  @override
  Future<List<ChannelReward>> rewards(String slug) => _by[slug]!.rewards(slug);

  @override
  Future<void> redeem(
    String slug,
    String rewardId, {
    required String transactionId,
    String? message,
  }) => _by[slug]!.redeem(
    slug,
    rewardId,
    transactionId: transactionId,
    message: message,
  );
}
