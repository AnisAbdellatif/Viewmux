import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/dev/stream_probe.dart';

void main() {
  test('rejects local media before starting FFmpeg', () async {
    await expectLater(
      probeStream(Uri.file('/tmp/playlist.m3u8'), [0]),
      throwsStateError,
    );
  });
}
