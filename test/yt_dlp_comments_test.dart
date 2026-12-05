import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/repositories/comments_repository.dart';
import 'package:viewmux/data/services/yt_dlp_service.dart';

/// A stand-in yt-dlp: answers with as many comments as `max_comments=` asks
/// for, up to [available], so the paging arithmetic runs without a network.
YtDlpService _fake(Directory dir, {required int available, String extra = ''}) {
  final script = File('${dir.path}/yt-dlp')
    ..writeAsStringSync('''#!/bin/sh
for a in "\$@"; do case "\$a" in youtube:max_comments=*) n=\${a#youtube:max_comments=}; n=\${n%%,*};; esac; done
case "\$*" in *channel/*) printf '%s' '$extra'; exit 0;; esac
printf '{"comments":['
i=1
while [ \$i -le \$n ] && [ \$i -le $available ]; do
  [ \$i -gt 1 ] && printf ','
  printf '{"id":"c%s","parent":"root","text":"t","author":"@a","like_count":3,"timestamp":1700000000}' \$i
  i=\$((i+1))
done
printf ']}'
''');
  Process.runSync('chmod', ['+x', script.path]);
  return YtDlpService(executable: script.path);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ytdlp_fake'));
  tearDown(() => dir.deleteSync(recursive: true));

  const video = 'dQw4w9WgXcQ';

  test('pages return only what is new and stop at the end', () async {
    final repo = CommentsRepository(ytDlp: _fake(dir, available: 45));

    final first = await repo.load(video);
    expect(first.comments.map((c) => c.id).first, 'c1');
    expect(first.comments, hasLength(20));
    expect(first.nextPageToken, '40');

    final second = await repo.load(video, pageToken: first.nextPageToken);
    expect(second.comments.first.id, 'c21');
    expect(second.comments, hasLength(20));

    final third = await repo.load(video, pageToken: second.nextPageToken);
    expect(third.comments, hasLength(5));
    expect(third.nextPageToken, isNull);
  });

  test('no comments reads as unavailable', () async {
    final repo = CommentsRepository(ytDlp: _fake(dir, available: 0));
    expect(repo.load(video), throwsA(isA<CommentsUnavailableException>()));
  });

  test('a channel avatar is read from the channel page, as https', () async {
    final service = _fake(
      dir,
      available: 0,
      extra:
          '{"thumbnails":[{"id":"0","url":"https://x/banner"},'
          '{"id":"avatar_uncropped","url":"//yt3.example/pic"}]}',
    );
    expect(
      await service.channelAvatar('UCVlfe3MRSCZSeIWByrWHhkg'),
      'https://yt3.example/pic',
    );
  });

  test('ids that are not YouTube ids never reach the command line', () {
    final service = _fake(dir, available: 1);
    expect(
      service.comments('x; rm -rf /', count: 5),
      throwsA(isA<YtDlpException>()),
    );
  });

  test('a dead session reads as expired, not as an empty feed', () {
    final script = File('${dir.path}/dead')
      ..writeAsStringSync(
        '#!/bin/sh\n'
        "echo 'WARNING: [youtube:tab] The provided YouTube account cookies are "
        "no longer valid.' >&2\n",
      );
    Process.runSync('chmod', ['+x', script.path]);
    final service = YtDlpService(executable: script.path);
    expect(
      service.homeVideos(),
      throwsA(
        isA<YtDlpException>().having(
          (e) => e.message,
          'message',
          contains('sign-in has expired'),
        ),
      ),
    );
  });
}
