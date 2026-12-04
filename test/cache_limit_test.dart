import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/cache_limit.dart';
import 'package:viewmux/domain/models/media_track.dart';
import 'package:viewmux/playback/shared_cache_budget.dart';

void main() {
  final url = Uri.parse('https://example.com/media');
  VideoTrack video(double? rate) =>
      VideoTrack(formatId: 'v', url: url, bitrateKbps: rate);
  AudioTrack audio(double? rate) =>
      AudioTrack(formatId: 'a', url: url, bitrateKbps: rate);
  const size = CacheLimit(window: null, megabytes: 100);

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
    expect(size.readAhead(video(null), null), const Duration(seconds: 16));
    expect(
      size.readAhead(video(double.nan), null),
      const Duration(seconds: 16),
    );
    expect(size.readAhead(video(1e12), null), const Duration(milliseconds: 1));
    expect(const CacheLimit().readAhead(null, null), defaultAhead);
    expect(const CacheLimit(window: null).readAhead(null, null), isNull);
  });

  test('size budget splits across tabs and tighter time still wins', () {
    expect(
      size.readAhead(video(8000), null, tabs: 2),
      const Duration(seconds: 50),
    );
    expect(
      size.readAhead(video(16000), null, tabs: 2),
      const Duration(seconds: 25),
    );
    expect(
      const CacheLimit(megabytes: 100).readAhead(video(8000), null, tabs: 2),
      const Duration(seconds: 15),
    );
  });

  test('joining and leaving redistribute the budget among loaded tabs', () {
    final budget = SharedCacheBudget();
    final a = <int>[];
    final b = <int>[];
    budget.update(a.add, holdsVideo: true);
    budget.update(b.add, holdsVideo: true);
    budget.update(b.add, holdsVideo: true);
    budget.update(b.add, holdsVideo: false);
    expect(a, [1, 2, 1]);
    expect(b, [2]);
  });
}
