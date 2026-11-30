import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/media_ref.dart';
import 'package:viewmux/domain/models/tab_route.dart';

void main() {
  group('KickChannelRoute', () {
    test('equality and hash code behave correctly', () {
      expect(const KickChannelRoute('a'), equals(const KickChannelRoute('a')));
      expect(
        const KickChannelRoute('a').hashCode,
        equals(const KickChannelRoute('a').hashCode),
      );
      expect(
        const KickChannelRoute('a'),
        isNot(equals(const KickChannelRoute('b'))),
      );
      expect(
        const KickChannelRoute('a'),
        isNot(equals(const WatchRoute(media: MediaRef.kick('a')))),
      );
    });
  });
}
