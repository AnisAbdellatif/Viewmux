import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/data/repositories/channel_repository.dart';
import 'package:viewmux/data/services/yt_dlp_service.dart';

const _id = 'UCVlfe3MRSCZSeIWByrWHhkg';

/// A stand-in yt-dlp that answers a channel page with one avatar.
YtDlpService _fake(Directory dir) {
  final script = File('${dir.path}/yt-dlp')
    ..writeAsStringSync('''#!/bin/sh
printf '%s' '{"thumbnails":[{"id":"avatar_uncropped","url":"https://yt3.example/a.jpg"}]}'
''');
  Process.runSync('chmod', ['+x', script.path]);
  return YtDlpService(executable: script.path);
}

Future<SharedPreferencesWithCache> _prefs() =>
    SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: PreferenceKeys.all,
      ),
    );

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('avatar_fake');
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a found avatar survives a new repository', () async {
    final prefs = await _prefs();
    final first = ChannelRepository(ytDlp: _fake(dir), store: prefs);
    expect(await first.avatarUrl(_id), 'https://yt3.example/a.jpg');

    // No yt-dlp at all: only the stored answer can satisfy this.
    final second = ChannelRepository(
      ytDlp: YtDlpService(executable: '/usr/bin/false'),
      store: prefs,
    );
    expect(await second.avatarUrl(_id), 'https://yt3.example/a.jpg');
  });

  test('stored values that are not https URLs are ignored', () async {
    final prefs = await _prefs();
    await prefs.setString(
      ChannelRepository.key,
      '{"$_id":"http://x/a.jpg","b":3}',
    );
    final repo = ChannelRepository(
      ytDlp: YtDlpService(executable: '/usr/bin/false'),
      store: prefs,
    );
    expect(await repo.avatarUrl(_id), isNull);
  });
}
