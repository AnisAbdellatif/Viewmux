import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/ui/kick/kick_channel_body.dart';

void main() {
  testWidgets('theater expands the stage and keeps chat collapsible', (
    tester,
  ) async {
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous!);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    const stageKey = ValueKey('stage');
    const chatKey = ValueKey('chat');
    const navKey = ValueKey('nav');
    var theaterMode = false;
    var chatOpen = true;
    late StateSetter setHostState;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return KickChannelBody(
                stage: const ColoredBox(key: stageKey, color: Colors.black),
                header: const SizedBox(height: 60),
                stats: const SizedBox.shrink(),
                about: const SizedBox.shrink(),
                chat: const SizedBox(key: chatKey),
                chatOpen: chatOpen,
                onOpenChat: () => setState(() => chatOpen = true),
                nav: const SizedBox(key: navKey, width: 260),
                theaterMode: theaterMode,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stage = find.byKey(stageKey);
    final chat = find.byKey(chatKey);
    final nav = find.byKey(navKey);
    final stageElement = tester.element(stage);
    final chatElement = tester.element(chat);
    expect(nav, findsOneWidget);
    expect(tester.getSize(stage).height, lessThan(720));

    setHostState(() => theaterMode = true);
    await tester.pumpAndSettle();
    expect(nav, findsNothing);
    expect(tester.getSize(stage).height, 720);
    expect(tester.element(stage), same(stageElement));
    expect(tester.element(chat), same(chatElement));

    setHostState(() => chatOpen = false);
    await tester.pumpAndSettle();
    expect(chat, findsNothing);
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    expect(chat, findsOneWidget);

    setHostState(() => theaterMode = false);
    await tester.pumpAndSettle();
    expect(nav, findsOneWidget);
    expect(tester.element(stage), same(stageElement));
    expect(chat, findsOneWidget);
  });
}
