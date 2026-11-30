import 'dart:math';

const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// A ULID (Crockford base32, 10 time + 16 random characters), which is what
/// Kick's page sends as a redeem's `transaction_id`.
///
/// Implemented here rather than in kicksdk because the web build cannot import
/// kicksdk and must make the same id.
String newTransactionId({DateTime? now, Random? random}) {
  var time = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final timeChars = List<String>.filled(10, '');
  for (var i = 9; i >= 0; i--) {
    timeChars[i] = _alphabet[time % 32];
    time ~/= 32;
  }

  final r = random ?? Random.secure();
  final randomChars = List<String>.generate(
    16,
    (_) => _alphabet[r.nextInt(32)],
  );

  return '${timeChars.join()}${randomChars.join()}';
}
