import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/youtube_progress_service.dart';

// These shapes are written from how the website's answers are known to look,
// not recorded from a live account (see the service's doc comment).
void main() {
  test('reads both the older and the newer progress shapes', () {
    final json = {
      'contents': [
        {
          'videoRenderer': {
            'videoId': 'aaaaaaaaaaa',
            'thumbnailOverlays': [
              {
                'thumbnailOverlayResumePlaybackRenderer': {
                  'percentDurationWatched': 40,
                },
              },
            ],
            'navigationEndpoint': {
              'watchEndpoint': {'videoId': 'aaaaaaaaaaa'},
            },
          },
        },
        {
          'lockupViewModel': {
            'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
            'contentId': 'bbbbbbbbbbb',
            'contentImage': {
              'thumbnailViewModel': {
                'overlays': [
                  {
                    'thumbnailBottomOverlayViewModel': {
                      'progressBar': {
                        'thumbnailOverlayProgressBarViewModel': {
                          'startPercent': 100,
                        },
                      },
                    },
                  },
                ],
              },
            },
          },
        },
        // No bar, a zero bar and a playlist lockup are all not progress.
        {
          'videoRenderer': {'videoId': 'ccccccccccc'},
        },
        {
          'videoRenderer': {
            'videoId': 'ddddddddddd',
            'x': {'percentDurationWatched': 0},
          },
        },
        {
          'lockupViewModel': {
            'contentType': 'LOCKUP_CONTENT_TYPE_PLAYLIST',
            'contentId': 'PLeeeeeeeeeeeeee',
            'x': {'percentDurationWatched': 50},
          },
        },
      ],
    };
    expect(YoutubeProgressService.parseProgress(json), {
      'aaaaaaaaaaa': 0.4,
      'bbbbbbbbbbb': 1.0,
    });
  });

  test('finds the continuation token, and null on the last page', () {
    expect(
      YoutubeProgressService.continuationToken({
        'a': [
          {
            'continuationItemRenderer': {
              'continuationEndpoint': {
                'continuationCommand': {'token': 'TOKEN'},
              },
            },
          },
        ],
      }),
      'TOKEN',
    );
    expect(YoutubeProgressService.continuationToken({'a': 1}), isNull);
  });

  group('WebAuth', () {
    const jar =
        '# Netscape HTTP Cookie File\n'
        '.youtube.com\tTRUE\t/\tTRUE\t0\tSAPISID\tabc\n'
        '#HttpOnly_.youtube.com\tTRUE\t/\tTRUE\t0\tSID\tsid1\n'
        '.youtube.com\tTRUE\t/\tTRUE\t1\tOLD\tgone\n'
        '.google.com\tTRUE\t/\tTRUE\t0\tNID\tnotforyoutube\n';

    test('builds the cookie header and the hash an independent sha1 gives', () {
      final auth = WebAuth.fromJar(jar)!;
      expect(auth.cookieHeader, 'SAPISID=abc; SID=sid1');
      expect(
        auth.authorization(time: 1700000000),
        'SAPISIDHASH 1700000000_27b236f59d4ec583d7530f2c7055d2f9c6aecf92',
      );
    });

    test('is null without a SAPISID cookie', () {
      expect(
        WebAuth.fromJar('.youtube.com\tTRUE\t/\tTRUE\t0\tSID\tx\n'),
        isNull,
      );
    });
  });
}
