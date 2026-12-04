import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/playback/fvp_player.dart';

void main() {
  test('packet-cache seeks are forward with read-ahead left after landing', () {
    bool canSeek(int target, {int minAhead = 2000}) => canSeekInPacketBuffer(
      targetMs: target,
      positionMs: 10000,
      bufferedMs: 14000,
      minAheadMs: minAhead,
    );

    expect(canSeek(9999), isFalse);
    expect(canSeek(10000), isFalse);
    expect(canSeek(22000), isTrue);
    expect(canSeek(22001), isFalse);
    expect(canSeek(23999, minAhead: 0), isTrue);
    expect(canSeek(24000, minAhead: 0), isFalse);
  });
}
