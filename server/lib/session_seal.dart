/// Seals an account into the cookie value: AES-256-GCM under a key only this
/// server has, so the browser stores it but can neither read nor alter it.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

typedef Json = Map<String, Object?>;

final class SessionSealer {
  SessionSealer(String key) : _key = utf8.encode(key);

  /// A random key: sessions last until this process ends.
  factory SessionSealer.ephemeral() => SessionSealer(
    base64.encode([for (var i = 0; i < 32; i++) Random.secure().nextInt(256)]),
  );

  final List<int> _key;

  static const _version = 1;
  static final _cipher = AesGcm.with256bits();

  Future<SecretKey> _derived() =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: SecretKey(_key),
        info: utf8.encode('viewmux-relay session v$_version'),
      );

  Future<String> seal(Json payload) async {
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(payload)),
      secretKey: await _derived(),
    );
    return base64Url
        .encode(Uint8List.fromList([_version, ...box.concatenation()]))
        .replaceAll('=', '');
  }

  /// The payload, or null for anything that is not a value this key sealed.
  Future<Json?> open(String sealed) async {
    try {
      final bytes = base64Url.decode(base64Url.normalize(sealed));
      if (bytes.length < 1 + 12 + 16 || bytes[0] != _version) return null;
      final plain = await _cipher.decrypt(
        SecretBox.fromConcatenation(
          bytes.sublist(1),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: await _derived(),
      );
      final json = jsonDecode(utf8.decode(plain));
      return json is Map ? Json.from(json) : null;
    } on Object {
      return null; // wrong key, tampered, truncated, not base64
    }
  }
}
