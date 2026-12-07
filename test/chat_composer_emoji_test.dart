import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:viewmux/domain/models/kick_emote.dart';
import 'package:viewmux/ui/chat/widgets/chat_composer.dart';

void main() {
  testWidgets('emoji categories open under the Material UI app', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final emotes = FutureProvider<List<KickEmoteSet>>((ref) async => []);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposer(
                signedIn: true,
                emotes: emotes,
                onSend: (_) async => null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Emotes and emoji'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Emoji'));
    await tester.pumpAndSettle();

    expect(find.byType(EmojiPicker), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
