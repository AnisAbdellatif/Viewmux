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
    test(
      'reads a live channel with livestream, thumbnail, title, and viewers',
      () {
        final json = <String, Object?>{
          'username': 'Trainwreckstv',
          'profile_pic': 'https://kick.com/train.png',
          'live': true,
          'session_title': 'Late Night Gamba & Chill',
          'viewer_count': 15420,
          'thumbnail_url': 'https://kick.com/thumb.jpg',
          'category': 'Slots & Casino',
          'started_at': '2026-11-29 10:30:00',
        };

        final status = KickChannelStatus.fromChannel('TRAINWRECKSTV', json);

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
      },
    );

    test('reads an offline channel', () {
      final json = <String, Object?>{
        'username': 'OfflineStreamer',
        'profile_pic': 'https://kick.com/avatar.png',
        'live': false,
      };

      final status = KickChannelStatus.fromChannel('offlinestreamer', json);

      expect(status.slug, 'offlinestreamer');
      expect(status.name, 'OfflineStreamer');
      expect(status.avatarUrl, 'https://kick.com/avatar.png');
      expect(status.isLive, isFalse);
      expect(status.live, isNull);
    });
  });
}
