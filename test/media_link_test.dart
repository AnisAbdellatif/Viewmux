import 'package:viewmux/domain/media_link.dart';
import 'package:viewmux/domain/models/media_ref.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MediaLink.parse', () {
    test('YouTube links and bare ids stay YouTube', () {
      expect(
        MediaLink.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        const MediaRef.youtube('dQw4w9WgXcQ'),
      );
      expect(
        MediaLink.parse('dQw4w9WgXcQ'),
        const MediaRef.youtube('dQw4w9WgXcQ'),
      );
    });

    test('a Kick channel link is a lower-cased slug', () {
      expect(
        MediaLink.parse('https://kick.com/xQc'),
        const MediaRef.kick('xqc'),
      );
      expect(
        MediaLink.parse(' https://www.kick.com/some_streamer/ '),
        const MediaRef.kick('some_streamer'),
      );
    });

    test('a bare word is a search, never a Kick channel', () {
      expect(MediaLink.parse('xqc'), isNull);
    });

    test("Kick's own pages are not channels", () {
      expect(MediaLink.parse('https://kick.com/browse'), isNull);
      expect(MediaLink.parse('https://kick.com/categories'), isNull);
      expect(MediaLink.parse('https://kick.com/'), isNull);
    });

    test('a Kick VOD link is a video, not the channel', () {
      final ref = MediaLink.parse(
        'https://kick.com/xQc/videos/AB50658C-3257-4BBC-A1A0-FA82A30C3F70',
      );
      expect(
        ref,
        const MediaRef.kickVideo('ab50658c-3257-4bbc-a1a0-fa82a30c3f70'),
      );
      expect(ref?.channel, 'xqc');

      final bare = MediaLink.parse(
        'https://kick.com/video/AB50658C-3257-4BBC-A1A0-FA82A30C3F70',
      );
      expect(
        bare,
        const MediaRef.kickVideo('ab50658c-3257-4bbc-a1a0-fa82a30c3f70'),
      );
      expect(bare?.channel, isNull);

      expect(MediaLink.parse('https://kick.com/xqc/videos/abc'), isNull);
      expect(MediaLink.parse('https://kick.com/xqc/clips/clip_01ABC'), isNull);
      expect(
        MediaLink.parse(
          'https://kick.com/browse/videos/AB50658C-3257-4BBC-A1A0-FA82A30C3F70',
        ),
        isNull,
      );
    });

    test('MediaRef equality', () {
      expect(
        const MediaRef.kickVideo('u', channel: 'a') ==
            const MediaRef.kickVideo('u', channel: 'b'),
        isTrue,
      );
      expect(
        const MediaRef.kickVideo('xqc') == const MediaRef.kick('xqc'),
        isFalse,
      );
    });
  });

  test('pageUrl round-trips through parse', () {
    for (final ref in const [
      MediaRef.youtube('dQw4w9WgXcQ'),
      MediaRef.kick('xqc'),
      MediaRef.kickVideo(
        'ab50658c-3257-4bbc-a1a0-fa82a30c3f70',
        channel: 'xqc',
      ),
    ]) {
      expect(MediaLink.parse(ref.pageUrl), ref);
    }
  });

  group('KickLink.channelOrNameOf', () {
    test('takes a link, a schemeless link, a name and an @name', () {
      expect(KickLink.channelOrNameOf('https://kick.com/xQc'), 'xqc');
      expect(KickLink.channelOrNameOf('kick.com/xQc'), 'xqc');
      expect(KickLink.channelOrNameOf('www.kick.com/adin_ross'), 'adin_ross');
      expect(KickLink.channelOrNameOf('  xQc  '), 'xqc');
      expect(KickLink.channelOrNameOf('@xQc'), 'xqc');
    });

    test('refuses what cannot be a channel', () {
      for (final input in [
        '',
        '@',
        'two words',
        'browse',
        'https://kick.com/xqc/videos/1',
        'https://youtube.com/xqc',
        'xqc!',
      ]) {
        expect(KickLink.channelOrNameOf(input), isNull, reason: input);
      }
    });
  });
}
