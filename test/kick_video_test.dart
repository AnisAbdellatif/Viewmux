import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_video.dart';
import 'package:viewmux/domain/models/media_ref.dart';

void main() {
  group('KickVideo.fromJson', () {
    test('parses list-shaped map with channel fallback', () {
      final video = KickVideo.fromJson(
        const {
          'uuid': 'u1',
          'livestream_id': 1,
          'title': '  Hello ',
          'source': 'https://e.invalid/m.m3u8',
          'started_at': '2026-11-28 21:54:07',
          'duration_ms': 35443000,
          'views': 36429,
          'category': 'Factorio',
        },
        channel: 'XQC',
      );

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
  });
}
