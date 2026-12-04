import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/data/repositories/playback_log.dart';
import 'package:viewmux/domain/models/media_ref.dart';
import 'package:viewmux/domain/models/playback_event.dart';

import 'support/fake_preferences_store.dart';

void main() {
  test('retains the newest events and reloads them from storage', () async {
    final store = FakePreferencesStore();
    final log = PlaybackLog(store);
    addTearDown(log.dispose);
    for (var i = 0; i <= PlaybackLog.capacity; i++) {
      log.record(
        1,
        PlaybackEvent.seekRequested,
        site: MediaSite.kick,
        targetMs: i,
      );
    }
    await Future<void>.delayed(Duration.zero);
    final reopened = PlaybackLog(store);
    addTearDown(reopened.dispose);
    final lines = const LineSplitter().convert(reopened.text);
    expect(lines, hasLength(PlaybackLog.capacity));
    expect(jsonDecode(lines.first), containsPair('targetMs', 1));
    expect(
      jsonDecode(lines.last),
      containsPair('targetMs', PlaybackLog.capacity),
    );
  });

  test('clear wins over pending writes and removes only the log', () async {
    final store = FakePreferencesStore({PreferenceKeys.maxHeight: 720});
    final log = PlaybackLog(store);
    addTearDown(log.dispose);
    log.record(1, PlaybackEvent.resolveStarted);
    await Future<void>.value();
    await log.clear();
    expect(log.text, isEmpty);
    expect(store.containsKey(PlaybackLog.key), isFalse);
    expect(store.getInt(PreferenceKeys.maxHeight), 720);
  });
}
