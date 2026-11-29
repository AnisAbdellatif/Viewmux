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

    test("Kick's own pages and VOD links are not channels", () {
      expect(MediaLink.parse('https://kick.com/browse'), isNull);
      expect(MediaLink.parse('https://kick.com/categories'), isNull);
      expect(MediaLink.parse('https://kick.com/xqc/videos/abc'), isNull);
      expect(MediaLink.parse('https://kick.com/'), isNull);
    });
  });

  test('pageUrl round-trips through parse', () {
    for (final ref in const [
      MediaRef.youtube('dQw4w9WgXcQ'),
      MediaRef.kick('xqc'),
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
