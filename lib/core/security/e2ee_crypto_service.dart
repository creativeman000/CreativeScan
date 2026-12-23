import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'package:creative_scan/core/errors/app_failure.dart';

/// Authenticated metadata bound as AES-256-GCM AAD so blobs cannot be swapped,
/// replayed across documents, or silently downgraded.
class EncryptedEnvelopeContext {
  const EncryptedEnvelopeContext({
    required this.blobId,
    required this.documentId,
    required this.revision,
  });

  final String blobId;
  final String documentId;
  final int revision;

  List<int> toAadBytes() {
    return utf8.encode('CSB1|v1|$blobId|$documentId|$revision');
  }
}

/// Real client-side E2EE service using the maintained `cryptography` package
/// (Apache-2.0). Never implements custom cryptographic primitives.
///
/// Binary envelope format (`CSB1`):
/// - `[0..3]`   Magic ASCII `CSB1`
/// - `[4]`      Format version (`0x01`)
/// - `[5]`      Algorithm ID (`0x01` = AES-256-GCM, 96-bit nonce, 128-bit tag)
/// - `[6..17]`  12-byte random unique nonce generated via CSPRNG
/// - `[18..33]` 16-byte GCM authentication tag
/// - `[34..37]` 4-byte big-endian ciphertext byte length
/// - `[38..]`   Ciphertext payload
class E2eeCryptoService {
  E2eeCryptoService({AesGcm? cipher, Hkdf? hkdf})
    : _cipher = cipher ?? AesGcm.with256bits(),
      _hkdf = hkdf ?? Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static const List<int> magicBytes = <int>[0x43, 0x53, 0x42, 0x31]; // "CSB1"
  static const int formatVersion = 0x01;
  static const int algorithmAes256Gcm = 0x01;
  static const int nonceLength = 12;
  static const int macLength = 16;
  static const int headerLength = 4 + 1 + 1 + nonceLength + macLength + 4; // 38
  static const int keyLength = 32; // 256-bit

  final AesGcm _cipher;
  final Hkdf _hkdf;

  /// Generates a fresh 256-bit key using the platform CSPRNG.
  Future<Uint8List> generateKey256() async {
    final secretKey = await _cipher.newSecretKey();
    final bytes = await secretKey.extractBytes();
    return Uint8List.fromList(bytes);
  }

  /// Derives a 256-bit wrapping key from high-entropy recovery key bytes using
  /// HKDF-SHA256 with a domain-separated info tag.
  Future<Uint8List> deriveKeyFromRecoveryBytes(
    Uint8List recoveryKeyBytes, {
    required List<int> salt,
  }) async {
    if (recoveryKeyBytes.length < 16) {
      throw const CryptoFailure(
        'Recovery key material is too short.',
        code: 'INVALID_RECOVERY_KEY',
      );
    }
    final derived = await _hkdf.deriveKey(
      secretKey: SecretKey(recoveryKeyBytes),
      nonce: salt,
      info: utf8.encode('CreativeScan.MVK.Wrap.v1'),
    );
    return Uint8List.fromList(await derived.extractBytes());
  }

  /// Encrypts [plaintext] with AES-256-GCM using a fresh 96-bit random nonce
  /// and authenticates [context] via AAD.
  Future<Uint8List> encrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required EncryptedEnvelopeContext context,
  }) async {
    _assertKeyLength(key);
    final secretKey = SecretKey(key);
    final nonce = _cipher.newNonce();
    final secretBox = await _cipher.encrypt(
      plaintext,
      secretKey: secretKey,
      nonce: nonce,
      aad: context.toAadBytes(),
    );

    final ct = secretBox.cipherText;
    final mac = secretBox.mac.bytes;
    final out = BytesBuilder(copy: false)
      ..add(magicBytes)
      ..addByte(formatVersion)
      ..addByte(algorithmAes256Gcm)
      ..add(secretBox.nonce)
      ..add(mac);

    final lenData = ByteData(4)..setUint32(0, ct.length, Endian.big);
    out
      ..add(lenData.buffer.asUint8List())
      ..add(ct);
    return out.toBytes();
  }

  /// Verifies the `CSB1` envelope and decrypts [envelopeBytes].
  ///
  /// Throws [CryptoFailure] without returning partial plaintext if the key is
  /// wrong, the ciphertext or header was tampered with, or AAD does not match.
  Future<Uint8List> decrypt({
    required Uint8List envelopeBytes,
    required Uint8List key,
    required EncryptedEnvelopeContext context,
  }) async {
    _assertKeyLength(key);
    if (envelopeBytes.length < headerLength) {
      throw const CryptoFailure(
        'Encrypted payload is truncated or invalid.',
        code: 'TRUNCATED_ENVELOPE',
      );
    }

    for (var i = 0; i < magicBytes.length; i++) {
      if (envelopeBytes[i] != magicBytes[i]) {
        throw const CryptoFailure(
          'Unrecognized encrypted backup format.',
          code: 'BAD_MAGIC',
        );
      }
    }

    if (envelopeBytes[4] != formatVersion ||
        envelopeBytes[5] != algorithmAes256Gcm) {
      throw const CryptoFailure(
        'Unsupported encrypted backup version or algorithm.',
        code: 'UNSUPPORTED_ENVELOPE',
      );
    }

    const nonceStart = 6;
    const macStart = nonceStart + nonceLength;
    const lenStart = macStart + macLength;
    const ctStart = headerLength;

    final nonce = envelopeBytes.sublist(nonceStart, macStart);
    final macBytes = envelopeBytes.sublist(macStart, lenStart);
    final declaredLength = ByteData.sublistView(
      envelopeBytes,
      lenStart,
      ctStart,
    ).getUint32(0, Endian.big);

    if (ctStart + declaredLength != envelopeBytes.length) {
      throw const CryptoFailure(
        'Encrypted payload length mismatch (possible tampering).',
        code: 'LENGTH_MISMATCH',
      );
    }

    final cipherText = envelopeBytes.sublist(ctStart);
    final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));

    try {
      final clear = await _cipher.decrypt(
        secretBox,
        secretKey: SecretKey(key),
        aad: context.toAadBytes(),
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const CryptoFailure(
        'Authentication failed: wrong key or corrupted/tampered backup.',
        code: 'AUTH_TAG_FAILED',
      );
    } catch (_) {
      throw const CryptoFailure(
        'Unable to decrypt backup safely.',
        code: 'DECRYPT_ERROR',
      );
    }
  }

  /// Wraps a per-document Data Encryption Key (DEK) with the Master Vault Key.
  Future<Uint8List> wrapKey({
    required Uint8List keyToWrap,
    required Uint8List wrappingKey,
    required String keyId,
  }) {
    return encrypt(
      plaintext: keyToWrap,
      key: wrappingKey,
      context: EncryptedEnvelopeContext(
        blobId: 'keywrap-$keyId',
        documentId: keyId,
        revision: 1,
      ),
    );
  }

  /// Unwraps a per-document Data Encryption Key (DEK) using the Master Vault Key.
  Future<Uint8List> unwrapKey({
    required Uint8List wrappedKeyEnvelope,
    required Uint8List wrappingKey,
    required String keyId,
  }) {
    return decrypt(
      envelopeBytes: wrappedKeyEnvelope,
      key: wrappingKey,
      context: EncryptedEnvelopeContext(
        blobId: 'keywrap-$keyId',
        documentId: keyId,
        revision: 1,
      ),
    );
  }

  /// Best-effort zeroization of sensitive in-memory byte arrays after use.
  static void zeroize(Uint8List buffer) {
    buffer.fillRange(0, buffer.length, 0);
  }

  void _assertKeyLength(Uint8List key) {
    if (key.length != keyLength) {
      throw const CryptoFailure(
        'AES-256-GCM requires a 32-byte (256-bit) key.',
        code: 'INVALID_KEY_LENGTH',
      );
    }
  }
}
