import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_chat.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_controller.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_reducer.dart';
import 'package:viewmux/ui/chat/controllers/kick_chat_state.dart';
import 'package:viewmux/ui/chat/widgets/chat_look.dart';
import 'package:viewmux/ui/chat/widgets/chat_message_list.dart';
import 'package:viewmux/ui/chat/widgets/chat_pills.dart';
import 'package:viewmux/ui/chat/widgets/chat_rows.dart';

/// A chat with no engine behind it: the state is whatever the test applies.
class _FakeChat extends KickChatController {
  _FakeChat(super.tabId, this._initial);

  final KickChatState _initial;

  @override
  KickChatState build() => _initial;

  void apply(List<Object?> ops) => state = reduceChatOps(state, ops);
}

Map<String, Object?> _message(String id, String text) => {
  'op': 'append',
  'row': {
    'kind': 'message',
    'id': id,
    'msgId': 'm-$id',
    'username': 'Ann',
    'color': '#FF9D00',
    'parts': [
      {'t': 'text', 'text': text},
    ],
  },
};

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(brightness: Brightness.dark),
  home: Scaffold(body: child),
);

void main() {
  group('ChatMessageRow', () {
    const createdAt = '2026-09-08T17:59:10+00:00';
    const message = ChatMessage(
      id: 'r1',
      msgId: 'm1',
      username: 'Ann',
      color: '#FF9D00',
      createdAt: createdAt,
      parts: [
        ChatTextPart('hi '),
        ChatMentionPart(name: 'bob_42', key: 'bob_42'),
        ChatTextPart(' and @'),
      ],
      reply: ChatReply(
        username: 'carol',
        parts: [ChatTextPart('the question')],
      ),
      repeats: 3,
      deleted: 'banned',
    );

    testWidgets('draws everything a message carries', (tester) async {
      final tapped = <String>[];
      final look = ChatLook(
        settings: const ChatViewSettings(timestamps: true),
        // Verified later by a `verify` op, not in the part itself.
        isVerified: (part) => part.key == 'bob_42',
        onUserTap: (name, _) => tapped.add(name),
      );
      await tester.pumpWidget(_app(ChatMessageRow(message, look: look)));

      final at = DateTime.parse(createdAt).toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      expect(
        find.textContaining(
          '${two(at.hour)}:${two(at.minute)} ',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('×3'), findsOneWidget);
      expect(
        find.text('@bob_42'),
        findsOneWidget,
        reason: 'a verified mention',
      );
      expect(find.textContaining('hi ', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('(banned)', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Replying to', findRichText: true),
        findsOneWidget,
      );
      expect(
        tester.widget<Opacity>(find.byType(Opacity)).opacity,
        0.4,
        reason: 'deleted rows are greyed out',
      );

      await tester.tap(find.text('Ann'));
      await tester.tap(find.text('@bob_42'));
      await tester.tap(find.text('@carol'));
      expect(tapped, ['Ann', 'bob_42', 'carol']);
    });

    testWidgets('names are plain text when user cards are off', (tester) async {
      final look = ChatLook(
        settings: const ChatViewSettings(userCards: false),
        isVerified: (part) => part.verified,
      );
      await tester.pumpWidget(
        _app(
          ChatMessageRow(
            const ChatMessage(
              id: 'r1',
              msgId: 'm1',
              username: 'Ann',
              color: '#53fc18',
              parts: [ChatTextPart('plain')],
            ),
            look: look,
          ),
        ),
      );
      expect(find.text('Ann'), findsNothing, reason: 'not a widget of its own');
      expect(
        find.textContaining('Ann: plain', findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(Opacity), findsNothing);
    });
  });

  group('ChatHoldPill', () {
    test('counts what is waiting', () {
      expect(ChatHoldPill.label(0), 'Jump to latest ↓');
      expect(ChatHoldPill.label(1), '1 new message ↓');
      expect(ChatHoldPill.label(42), '42 new messages ↓');
      expect(ChatHoldPill.label(1500), '999+ new messages ↓');
    });

    testWidgets('jumps when pressed', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(
        _app(
          Center(child: ChatHoldPill(unseen: 2, onPressed: () => pressed++)),
        ),
      );
      await tester.tap(find.text('2 new messages ↓'));
      expect(pressed, 1);
    });
  });

  testWidgets('scrolling up holds the list still until the pill is pressed', (
    tester,
  ) async {
    const tabId = 1;
    final chat = _FakeChat(
      tabId,
      reduceChatOps(const KickChatState(), [
        for (var i = 0; i < 60; i++) _message('r$i', 'old $i'),
      ]),
    );
    final container = ProviderContainer(
      overrides: [kickChatProvider(tabId).overrideWith(() => chat)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _app(
          const SizedBox(height: 300, child: ChatMessageList(tabId: tabId)),
        ),
      ),
    );
    KickChatState state() => container.read(kickChatProvider(tabId));

    expect(find.textContaining('old 59', findRichText: true), findsOneWidget);
    expect(state().held, isFalse);

    // Dragging down scrolls back through history.
    await tester.drag(find.byType(ListView), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(state().held, isTrue);
    expect(find.text('Jump to latest ↓'), findsOneWidget);

    chat.apply([for (var i = 0; i < 3; i++) _message('n$i', 'new $i')]);
    await tester.pump();
    expect(find.text('3 new messages ↓'), findsOneWidget);
    expect(state().heldBack, 3);
    expect(
      find.textContaining('new 2', findRichText: true),
      findsNothing,
      reason: 'held back, not drawn under the reader',
    );

    await tester.tap(find.text('3 new messages ↓'));
    await tester.pumpAndSettle();
    expect(state().held, isFalse);
    expect(find.textContaining('new 2', findRichText: true), findsOneWidget);
    expect(find.byType(ChatHoldPill), findsNothing);
  });
}
