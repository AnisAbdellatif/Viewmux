import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_follow.dart';

/// `/api/v2/channels/<slug>` as Kick answers it.
///
/// `kick/channel-live-full.json` is a recorded live answer (from KickTracker's
/// recorder, 2026-09-24) trimmed to the fields that matter and with the
/// channel's identity replaced; its `livestream` object is Kick's, unedited
/// apart from the title, slug and language. BetterChat's fixtures are
/// smaller hand-made answers: one live with only a title, one offline.
void main() {
  Map<String, Object?> fixture(String path) =>
      jsonDecode(File('test/fixtures/$path').readAsStringSync())
          as Map<String, Object?>;

  test('a live channel, with everything Kick sends', () {
    final status = KickChannelStatus.fromChannelJson(
      'ExampleChannel',
      fixture('kick/channel-live-full.json'),
    );
    expect(status.slug, 'examplechannel');
    expect(status.name, 'ExampleChannel');
    expect(status.avatarUrl, endsWith('example-fullsize.webp'));
    expect(status.isLive, isTrue);

    final live = status.live!;
    expect(live.title, 'Ranked grind | !socials');
    expect(live.viewerCount, 321);
    expect(live.viewersLabel, '321 viewers');
    expect(live.category, 'EA Sports FC 27');
    expect(
      live.thumbnailUrl,
      'https://stream.kick.com/thumbnails/livestream/2000/thumb0/'
      'video_thumbnail/thumb0.jpg',
    );
    // Kick writes it without a zone; it is UTC.
    expect(live.startedAt, DateTime.utc(2026, 9, 23, 22, 2, 9));
    expect(live.uptimeLabel(DateTime.utc(2026, 9, 24, 0, 16, 30)), '2h 14m');
    expect(live.uptimeLabel(DateTime.utc(2026, 9, 23, 22, 9, 9)), '7m');
  });

  test('a live channel with only a title still counts as live', () {
    final status = KickChannelStatus.fromChannelJson(
      'xqc',
      fixture('betterchat/kick/channel-live.json'),
    );
    expect(status.name, 'xQc');
    expect(status.isLive, isTrue);
    expect(status.live!.title, 'JUST CHATTING');
    expect(status.live!.viewerCount, isNull);
    expect(status.live!.viewersLabel, isEmpty);
    expect(status.live!.category, isNull);
    expect(status.live!.thumbnailUrl, isNull);
    expect(status.live!.uptimeLabel(DateTime.now()), isEmpty);
  });

  test('an offline channel: livestream is null', () {
    final status = KickChannelStatus.fromChannelJson(
      'xqc',
      fixture('betterchat/kick/channel.json'),
    );
    expect(status.name, 'xQc');
    expect(status.isLive, isFalse);
    expect(status.live, isNull);
  });

  test('is_live false is offline, whatever else livestream carries', () {
    final status = KickChannelStatus.fromChannelJson('a', {
      'livestream': {'is_live': false, 'session_title': 'ended'},
    });
    expect(status.isLive, isFalse);
  });

  test('viewer counts read the way a viewer reads them', () {
    String label(int count) => KickLiveSession(viewerCount: count).viewersLabel;
    expect(label(1), '1 viewer');
    expect(label(999), '999 viewers');
    expect(label(1240), '1.2K viewers');
    expect(label(45000), '45K viewers');
    expect(label(2400000), '2.4M viewers');
  });

  test('a start time with a zone is taken as written', () {
    final live = KickLiveSession.fromJson({
      'start_time': '2026-09-23T22:02:09+02:00',
    });
    expect(live.startedAt, DateTime.utc(2026, 9, 23, 20, 2, 9));
  });
}
