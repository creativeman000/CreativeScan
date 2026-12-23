import 'package:flutter_test/flutter_test.dart';

import 'package:creative_scan/core/utilities/format_utils.dart';

void main() {
  group('FormatUtils.formatBytes', () {
    test('formats zero and negative sizes safely', () {
      expect(FormatUtils.formatBytes(0), '0 B');
      expect(FormatUtils.formatBytes(-12), '0 B');
    });

    test('formats bytes, kilobytes, megabytes, and gigabytes', () {
      expect(FormatUtils.formatBytes(512), '512 B');
      expect(FormatUtils.formatBytes(1536), '1.5 KB');
      expect(FormatUtils.formatBytes(20 * 1024), '20 KB');
      expect(FormatUtils.formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(FormatUtils.formatBytes(2 * 1024 * 1024 * 1024), '2.0 GB');
    });
  });

  group('FormatUtils.formatRelativeDate', () {
    test('formats recent timestamps relative to reference time', () {
      final now = DateTime.utc(2026, 12, 19, 12, 0);
      expect(
        FormatUtils.formatRelativeDate(
          now.subtract(const Duration(seconds: 20)),
          now: now,
        ),
        'Just now',
      );
      expect(
        FormatUtils.formatRelativeDate(
          now.subtract(const Duration(minutes: 15)),
          now: now,
        ),
        '15m ago',
      );
      expect(
        FormatUtils.formatRelativeDate(
          now.subtract(const Duration(hours: 3)),
          now: now,
        ),
        '3h ago',
      );
      expect(
        FormatUtils.formatRelativeDate(
          now.subtract(const Duration(days: 1)),
          now: now,
        ),
        'Yesterday',
      );
      expect(
        FormatUtils.formatRelativeDate(
          now.subtract(const Duration(days: 4)),
          now: now,
        ),
        '4d ago',
      );
    });
  });
}
