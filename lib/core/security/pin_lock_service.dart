import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'package:creative_scan/core/security/secure_key_store.dart';

/// Salted SHA-256 PIN lock stored strictly inside Android Keystore / iOS Keychain.
///
/// NOTE: PIN app lock only protects opening the UI and is SEPARATE from
/// AES-256-GCM file encryption.
class PinLockService {
  PinLockService(this._keyStore, {Random? random})
    : _random = random ?? Random.secure();

  static const String _pinHashKey = 'cs_pin_hash_v1';
  static const String _pinSaltKey = 'cs_pin_salt_v1';

  final SecureKeyStore _keyStore;
  final Random _random;

  Future<bool> hasPin() async {
    return (await _keyStore.readString(_pinHashKey)) != null;
  }

  Future<void> setPin(String pin) async {
    if (pin.length < 4) {
      throw ArgumentError('PIN must be at least 4 digits.');
    }
    final salt = Uint8List.fromList(
      List<int>.generate(16, (_) => _random.nextInt(256)),
    );
    final hash = await _hashPin(pin, salt);
    await _keyStore.writeBytes(_pinSaltKey, salt);
    await _keyStore.writeString(_pinHashKey, hash);
  }

  Future<bool> verifyPin(String candidate) async {
    final salt = await _keyStore.readBytes(_pinSaltKey);
    final expected = await _keyStore.readString(_pinHashKey);
    if (salt == null || expected == null) return false;
    final actual = await _hashPin(candidate, salt);
    return actual == expected;
  }

  Future<void> removePin() async {
    await _keyStore.delete(_pinSaltKey);
    await _keyStore.delete(_pinHashKey);
  }

  Future<String> _hashPin(String pin, Uint8List salt) async {
    final input = BytesBuilder(copy: false)
      ..add(salt)
      ..add(utf8.encode(pin));
    final digest = await Sha256().hash(input.toBytes());
    return base64UrlEncode(digest.bytes);
  }
}
