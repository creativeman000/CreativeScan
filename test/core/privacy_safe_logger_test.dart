import 'package:flutter_test/flutter_test.dart';

import 'package:creative_scan/core/services/privacy_safe_logger.dart';

void main() {
  group('PrivacySafeLogger.sanitizeMetadata', () {
    test('redacts sensitive keys and values', () {
      final sanitized = PrivacySafeLogger.sanitizeMetadata(<String, Object?>{
        'documentId': 'doc-123',
        'pageCount': 3,
        'password': 'super-secret-password',
        'accessToken': 'ya29.fake-token',
        'encryptionKey': 'base64-key-material',
        'recoveryPhrase': 'word1 word2 word3',
        'ocrText': 'Confidential bank statement',
        'note': 'Bearer abcdef123456',
      });

      expect(sanitized['documentId'], 'doc-123');
      expect(sanitized['pageCount'], '3');
      expect(sanitized['password'], '[REDACTED]');
      expect(sanitized['accessToken'], '[REDACTED]');
      expect(sanitized['encryptionKey'], '[REDACTED]');
      expect(sanitized['recoveryPhrase'], '[REDACTED]');
      expect(sanitized['ocrText'], '[REDACTED]');
      expect(sanitized['note'], '[REDACTED]');
    });

    test('truncates unexpectedly long non-sensitive values', () {
      final longValue = List<String>.filled(120, 'a').join();
      final sanitized = PrivacySafeLogger.sanitizeMetadata(<String, Object?>{
        'stage': longValue,
      });

      expect(sanitized['stage']?.length, 80);
      expect(sanitized['stage'], endsWith('...'));
    });
  });
}
