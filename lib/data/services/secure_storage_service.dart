import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypted key/value storage, backed by the OS keychain.
///
/// Nothing uses this yet — it is in place for credentials and tokens, which
/// must never go anywhere near [SharedPreferences]: preferences are plain text
/// on disk and readable by anything running as the user.
///
/// Platform backing: Windows uses the Credential Manager (wincred); Linux uses
/// libsecret, which means a Linux build needs `libsecret-1-dev` and
/// `libjsoncpp-dev` present and a Secret Service provider (gnome-keyring or
/// KWallet) running at runtime.
final class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  Future<String?> read(String key) => _storage.read(key: key);

  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  Future<void> delete(String key) => _storage.delete(key: key);

  Future<bool> contains(String key) => _storage.containsKey(key: key);

  /// Wipes everything this app stored. Intended for a sign-out.
  Future<void> clear() => _storage.deleteAll();
}
