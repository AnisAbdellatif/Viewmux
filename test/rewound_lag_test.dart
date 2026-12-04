import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/playback/fvp_player.dart';

void main() {
  Duration s(int n) => Duration(seconds: n);

  test('starts at the rewind and holds while playing at 1x', () {
    expect(
      rewoundLag(
        rewoundBy: s(15),
        sinceOpen: Duration.zero,
        played: Duration.zero,
      ),
      s(15),
    );
    expect(
      rewoundLag(rewoundBy: s(15), sinceOpen: s(30), played: s(30)),
      s(15),
    );
  });

  test('a stall or the reopen widens it, a faster rate narrows it', () {
    expect(
      rewoundLag(rewoundBy: s(15), sinceOpen: s(30), played: s(26)),
      s(19),
    );
    expect(
      rewoundLag(rewoundBy: s(15), sinceOpen: s(10), played: s(15)),
      s(10),
    );
  });

  test('never negative', () {
    expect(
      rewoundLag(rewoundBy: s(2), sinceOpen: s(1), played: s(10)),
      Duration.zero,
    );
  });
}
