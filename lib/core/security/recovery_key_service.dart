import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'package:creative_scan/core/errors/app_failure.dart';

/// Generates, formats, parses, and verifies high-entropy 256-bit recovery keys
/// for zero-knowledge encrypted backup restore.
///
/// Format: 52 Crockford/RFC-4648 Base32 uppercase chars grouped as 13 chunks of
/// 4 characters (`XXXX-XXXX-...`) representing 256 bits of CSPRNG entropy.
/// The plaintext recovery key is NEVER uploaded to Google Drive or logged.
class RecoveryKeyService {
  RecoveryKeyService({Random? random}) : _random = random ?? Random.secure();

  static const String _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final Random _random;

  /// Generates a fresh 256-bit (32-byte) recovery key formatted for offline save.
  String generateFormattedRecoveryKey() {
    final bytes = Uint8List.fromList(
      List<int>.generate(32, (_) => _random.nextInt(256)),
    );
    return encodeBase32Grouped(bytes);
  }

  /// Encodes raw bytes to Base32 grouped into 4-character segments.
  String encodeBase32Grouped(Uint8List bytes) {
    final buffer = StringBuffer();
    var bits = 0;
    var value = 0;

    for (final byte in bytes) {
      value = (value << 8) | byte;
      bits += 8;
      while (bits >= 5) {
        buffer.write(_alphabet[(value >> (bits - 5)) & 31]);
        bits -= 5;
      }
    }
    if (bits > 0) {
      buffer.write(_alphabet[(value << (5 - bits)) & 31]);
    }

    final raw = buffer.toString();
    final groups = <String>[];
    for (var i = 0; i < raw.length; i += 4) {
      final end = (i + 4 < raw.length) ? i + 4 : raw.length;
      groups.add(raw.substring(i, end));
    }
    return groups.join('-');
  }

  /// Decodes a user-entered formatted recovery key back into exact 32 bytes.
  Uint8List parseFormattedRecoveryKey(String formatted) {
    final clean = formatted.toUpperCase().replaceAll(RegExp(r'[\s\-]'), '');
    if (clean.length < 52) {
      throw const CryptoFailure(
        'Recovery key appears incomplete. Check every group and try again.',
        code: 'INVALID_RECOVERY_KEY_LENGTH',
      );
    }

    var bits = 0;
    var value = 0;
    final out = <int>[];

    for (var i = 0; i < clean.length; i++) {
      final idx = _alphabet.indexOf(clean[i]);
      if (idx == -1) {
        throw const CryptoFailure(
          'Recovery key contains invalid characters.',
          code: 'INVALID_RECOVERY_KEY_CHAR',
        );
      }
      value = (value << 5) | idx;
      bits += 5;
      if (bits >= 8) {
        out.add((value >> (bits - 8)) & 0xFF);
        bits -= 8;
      }
    }

    if (out.length < 32) {
      throw const CryptoFailure(
        'Recovery key could not be decoded to 256 bits.',
        code: 'INVALID_RECOVERY_KEY_BYTES',
      );
    }
    return Uint8List.fromList(out.sublist(0, 32));
  }

  /// Computes a non-reversible SHA-256 fingerprint hex prefix so the app can
  /// confirm the user re-entered the exact recovery key without storing it.
  Future<String> computeFingerprint(String formattedRecoveryKey) async {
    final bytes = parseFormattedRecoveryKey(formattedRecoveryKey);
    final hash = await Sha256().hash(bytes);
    return base64UrlEncode(hash.bytes);
  }

  /// Returns true if [candidate] matches the expected [fingerprint].
  Future<bool> verifyRecoveryKey({
    required String candidate,
    required String expectedFingerprint,
  }) async {
    try {
      final actual = await computeFingerprint(candidate);
      return actual == expectedFingerprint;
    } catch (_) {
      return false;
    }
  }
}
