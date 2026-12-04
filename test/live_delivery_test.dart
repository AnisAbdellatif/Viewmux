import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/live_delivery.dart';

void main() {
  test(
    'delivery warning requires sustained pressure and sustained recovery',
    () {
      final delivery = LiveDelivery();
      bool tick(int seconds, bool low, {bool active = true}) => delivery.update(
        DateTime.utc(2026, 1, 1, 0, 0, seconds),
        active: active,
        struggling: low,
      );
      expect(tick(0, true), isFalse);
      expect(tick(4, false), isFalse);
      expect(tick(5, true), isFalse);
      expect(tick(10, true), isTrue);
      expect(delivery.warning, isTrue);
      expect(tick(11, false), isFalse);
      expect(tick(16, false), isTrue);
      expect(delivery.warning, isFalse);
      tick(17, true);
      tick(22, true);
      expect(tick(23, true, active: false), isTrue);
      expect(delivery.warning, isFalse);
    },
  );
}
