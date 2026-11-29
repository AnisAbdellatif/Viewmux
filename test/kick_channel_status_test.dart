import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/domain/models/media_ref.dart';

void main() {
  group('KickFollow', () {
    test('normalizes slug to lowercase and computes label', () {
      final follow = KickFollow(
        slug: 'XqC',
        name: 'xQcOW',
        avatarUrl: 'https://example.com/pic.jpg',
      );
      expect(follow.slug, 'xqc');
      expect(follow.label, 'xQcOW');
      expect(follow.ref, const MediaRef.kick('xqc'));

      final noName = KickFollow(slug: 'Hikaru');
      expect(noName.slug, 'hikaru');
      expect(noName.label, 'hikaru');
    });

    test('serializes and deserializes correctly', () {
      final follows = [
        KickFollow(slug: 'xqc', name: 'Felix', avatarUrl: 'https://a.png'),
        KickFollow(slug: 'hikaru'),
      ];
      final encoded = KickFollow.encodeList(follows);
      final decoded = KickFollow.decodeList(encoded);

      expect(decoded.length, 2);
      expect(decoded[0].slug, 'xqc');
      expect(decoded[0].name, 'Felix');
      expect(decoded[0].avatarUrl, 'https://a.png');
      expect(decoded[1].slug, 'hikaru');
      expect(decoded[1].name, isNull);
      expect(decoded[1].avatarUrl, isNull);
    });

    test('decodeList handles invalid or empty inputs gracefully', () {
      expect(KickFollow.decodeList(null), isEmpty);
      expect(KickFollow.decodeList(''), isEmpty);
      expect(KickFollow.decodeList('not json'), isEmpty);
      expect(KickFollow.decodeList('{}'), isEmpty);
      expect(KickFollow.decodeList('[{"name":"no slug"}]'), isEmpty);
    });
  });

  group('KickChannelStatus', () {
    test('parses live channel JSON with livestream, thumbnail, title, and viewers', () {
      final json = <String, Object?>{
        'user': {
          'username': 'Trainwreckstv',
          'profile_pic': 'https://kick.com/train.png',
        },
        'livestream': {
          'session_title': 'Late Night Gamba & Chill',
          'viewer_count': 15420,
          'thumbnail': {
            'url': 'https://kick.com/thumb.jpg',
          },
          'categories': [
            {'id': 7, 'name': 'Slots & Casino'},
            {'id': 12, 'name': 'Just Chatting'},
          ],
          'start_time': '2026-11-29T10:30:00Z',
          'is_live': true,
        },
      };

      final status = KickChannelStatus.fromChannelJson('TRAINWRECKSTV', json);

      expect(status.slug, 'trainwreckstv');
      expect(status.name, 'Trainwreckstv');
      expect(status.avatarUrl, 'https://kick.com/train.png');
      expect(status.isLive, isTrue);
      expect(status.ref, const MediaRef.kick('trainwreckstv'));

      final live = status.live!;
      expect(live.title, 'Late Night Gamba & Chill');
      expect(live.viewerCount, 15420);
      expect(live.thumbnailUrl, 'https://kick.com/thumb.jpg');
      expect(live.category, 'Slots & Casino');
      expect(live.startedAt, DateTime.parse('2026-11-29T10:30:00Z'));
    });

    test('parses offline channel when livestream is null', () {
      final json = <String, Object?>{
        'user': {
          'username': 'OfflineStreamer',
          'profile_pic': 'https://kick.com/avatar.png',
        },
        'livestream': null,
      };

      final status = KickChannelStatus.fromChannelJson('offlinestreamer', json);

      expect(status.slug, 'offlinestreamer');
      expect(status.name, 'OfflineStreamer');
      expect(status.avatarUrl, 'https://kick.com/avatar.png');
      expect(status.isLive, isFalse);
      expect(status.live, isNull);
    });

    test('treats is_live: false as offline', () {
      final json = <String, Object?>{
        'user': {
          'username': 'JustEnded',
        },
        'livestream': {
          'session_title': 'Old stream',
          'is_live': false,
        },
      };

      final status = KickChannelStatus.fromChannelJson('justended', json);
      expect(status.isLive, isFalse);
      expect(status.live, isNull);
    });
  });
}
