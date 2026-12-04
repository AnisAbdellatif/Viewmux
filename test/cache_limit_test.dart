import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/cache_limit.dart';
import 'package:viewmux/domain/models/media_track.dart';

void main() {
  final url = Uri.parse('https://example.com/media');
  VideoTrack video(double? rate) =>
      VideoTrack(formatId: 'v', url: url, bitrateKbps: rate);
  AudioTrack audio(double? rate) =>
      AudioTrack(formatId: 'a', url: url, bitrateKbps: rate);
  const size = CacheLimit.size(100);

  test('size budget uses selected video and attached audio rates', () {
    expect(size.readAhead(video(8000), null), const Duration(seconds: 100));
    expect(
      size.readAhead(video(7000), audio(1000)),
      const Duration(seconds: 100),
    );
    expect(
      size.readAhead(video(15000), audio(1000)),
      const Duration(seconds: 50),
    );
    expect(
      size.readAhead(video(7488), audio(null)),
      const Duration(seconds: 100),
    );
  });

  test('missing rate stays finite; time and unlimited keep their behavior', () {
    const defaultAhead = Duration(seconds: 15);
    expect(size.readAhead(video(null), null), defaultAhead);
    expect(size.readAhead(video(double.nan), null), defaultAhead);
    expect(size.readAhead(video(1e12), null), const Duration(milliseconds: 1));
    expect(CacheLimit.defaultLimit.readAhead(null, null), defaultAhead);
    expect(const CacheLimit.unlimited().readAhead(null, null), isNull);
  });
}
