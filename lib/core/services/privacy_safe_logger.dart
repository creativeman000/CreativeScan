import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Privacy-safe logger for Creative Scan.
///
/// Design rules:
/// - Never logs document text, OCR output, image data, passwords, tokens,
///   recovery material, or encryption keys.
/// - Redacts sensitive-looking key/value pairs defensively.
/// - Emits diagnostics in debug builds only.
abstract final class PrivacySafeLogger {
  static final RegExp _sensitivePattern = RegExp(
    r'(password|passwd|token|secret|key|authorization|bearer|ocr|content|recovery)',
    caseSensitive: false,
  );

  static void info(
    String tag,
    String message, {
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    _emit(tag, 'INFO', message, metadata);
  }

  static void warning(
    String tag,
    String message, {
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    _emit(tag, 'WARN', message, metadata);
  }

  static void error(
    String tag,
    String message, {
    Object? error,
    Map<String, Object?> metadata = const <String, Object?>{},
  }) {
    final safeErrorType = error?.runtimeType.toString();
    final merged = <String, Object?>{...metadata, 'errorType': ?safeErrorType};
    _emit(tag, 'ERROR', message, merged);
  }

  /// Sanitizes metadata so sensitive fields are always replaced with `[REDACTED]`.
  static Map<String, String> sanitizeMetadata(Map<String, Object?> metadata) {
    final sanitized = <String, String>{};
    for (final entry in metadata.entries) {
      if (_sensitivePattern.hasMatch(entry.key)) {
        sanitized[entry.key] = '[REDACTED]';
      } else {
        sanitized[entry.key] = _sanitizeValue(entry.value);
      }
    }
    return sanitized;
  }

  static String _sanitizeValue(Object? value) {
    if (value == null) return 'null';
    final text = value.toString();
    if (_sensitivePattern.hasMatch(text)) {
      return '[REDACTED]';
    }
    if (text.length > 80) {
      return '${text.substring(0, 77)}...';
    }
    return text;
  }

  static void _emit(
    String tag,
    String level,
    String message,
    Map<String, Object?> metadata,
  ) {
    if (!kDebugMode) return;
    final sanitized = sanitizeMetadata(metadata);
    final suffix = sanitized.isEmpty ? '' : ' $sanitized';
    developer.log('[$level] $message$suffix', name: 'CreativeScan.$tag');
  }
}
