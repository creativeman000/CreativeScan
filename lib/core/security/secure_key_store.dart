import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction over Android Keystore / iOS Keychain for local key material.
///
/// Never store plaintext recovery keys, Master Vault Keys, or OAuth tokens in
/// SQLite `AppPreferences` or shared preferences.
abstract interface class SecureKeyStore {
  Future<void> writeBytes(String key, Uint8List value);
  Future<Uint8List?> readBytes(String key);
  Future<void> writeString(String key, String value);
  Future<String?> readString(String key);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

/// Platform-backed secure key storage via `flutter_secure_storage`
/// (Android Keystore EncryptedSharedPreferences / iOS Keychain).
class FlutterSecureKeyStore implements SecureKeyStore {
  const FlutterSecureKeyStore([
    this._storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(),
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    ),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<void> writeBytes(String key, Uint8List value) {
    return _storage.write(key: key, value: base64Encode(value));
  }

  @override
  Future<Uint8List?> readBytes(String key) async {
    final encoded = await _storage.read(key: key);
    if (encoded == null) return null;
    return base64Decode(encoded);
  }

  @override
  Future<void> writeString(String key, String value) {
    return _storage.write(key: key, value: value);
  }

  @override
  Future<String?> readString(String key) {
    return _storage.read(key: key);
  }

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

/// In-memory key store strictly for automated unit and widget tests.
class InMemorySecureKeyStore implements SecureKeyStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<void> writeBytes(String key, Uint8List value) async {
    _values[key] = base64Encode(value);
  }

  @override
  Future<Uint8List?> readBytes(String key) async {
    final encoded = _values[key];
    return encoded == null ? null : base64Decode(encoded);
  }

  @override
  Future<void> writeString(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<String?> readString(String key) async => _values[key];

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _values.clear();
  }
}
