import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_video.dart';
import 'package:viewmux/domain/models/media_ref.dart';

void main() {
  group('KickVideo.fromJson', () {
    test('reads who may watch from status, falling back to is_private', () {
      KickVideoAccess access(Map<String, Object?> extra) =>
          KickVideo.fromJson({'uuid': 'u', ...extra})!.access;

      expect(access({}), KickVideoAccess.public);
      expect(access({'status': 'public'}), KickVideoAccess.public);
      expect(access({'status': 'sub_only'}), KickVideoAccess.subscribersOnly);
      expect(
        access({'status': 'subscriber_only', 'is_private': true}),
        KickVideoAccess.subscribersOnly,
      );
      expect(access({'status': 'private'}), KickVideoAccess.private);
      expect(access({'is_private': true}), KickVideoAccess.private);
    });

    test('parses list-shaped map with channel fallback', () {
      final video = KickVideo.fromJson(const {
        'uuid': 'u1',
        'livestream_id': 1,
        'title': '  Hello ',
        'source': 'https://e.invalid/m.m3u8',
        'started_at': '2026-11-28 21:54:07',
        'duration_ms': 35443000,
        'views': 36429,
        'category': 'Factorio',
      }, channel: 'XQC');

      expect(video, isNotNull);
      expect(video!.title, 'Hello');
      expect(video.channel, 'xqc');
      expect(video.source, Uri.parse('https://e.invalid/m.m3u8'));
      expect(video.startedAt, DateTime.utc(2026, 11, 28, 21, 54, 7));
      expect(video.duration, const Duration(milliseconds: 35443000));
      expect(video.durationLabel, '9:50:43');
      expect(video.views, 36429);
      expect(video.ref, const MediaRef.kickVideo('u1'));
      expect(video.ref.channel, 'xqc');
    });

    test('parses single-shaped map with ISO 8601 zoned start time', () {
      final video = KickVideo.fromJson(const {
        'uuid': 'u1',
        'title': 'Hello',
        'started_at': '2026-11-28T21:54:07+00:00',
        'channel_slug': 'xqc',
        'channel_name': 'xQc',
        'profile_picture': 'p',
      });

      expect(video, isNotNull);
      expect(video!.startedAt, DateTime.utc(2026, 11, 28, 21, 54, 7));
      expect(video.channel, 'xqc');
      expect(video.channelName, 'xQc');
      expect(video.avatarUrl, 'p');
    });

    test('returns null for empty map without uuid', () {
      expect(KickVideo.fromJson(const {}), isNull);
    });

    test('handles empty title and empty source', () {
      final video = KickVideo.fromJson(const {
        'uuid': 'u',
        'title': '',
        'source': '',
      });

      expect(video, isNotNull);
      expect(video!.title, 'Untitled broadcast');
      expect(video.source, isNull);
      expect(video.durationLabel, '');
    });

    test('parses thumbnail_url and ignores empty string', () {
      final withThumb = KickVideo.fromJson(const {
        'uuid': 'u1',
        'thumbnail_url':
            'https://web.kick.com/api/v1/videos/u1/thumbnails/17723000.jpeg',
      });
      final emptyThumb = KickVideo.fromJson(const {
        'uuid': 'u2',
        'thumbnail_url': '',
      });

      expect(
        withThumb!.thumbnailUrl,
        'https://web.kick.com/api/v1/videos/u1/thumbnails/17723000.jpeg',
      );
      expect(emptyThumb!.thumbnailUrl, isNull);
    });
  });
}
