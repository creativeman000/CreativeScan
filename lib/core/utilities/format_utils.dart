import 'package:intl/intl.dart';

/// Pure formatting helpers shared across Creative Scan screens.
abstract final class FormatUtils {
  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = <String>['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unitIndex = 0;
    while (value >= 1024 && unitIndex < units.length - 1) {
      value /= 1024;
      unitIndex++;
    }
    final decimals = unitIndex == 0 ? 0 : (value < 10 ? 1 : 0);
    return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
  }

  static String formatShortDate(DateTime dateTime) {
    return DateFormat('d MMM yyyy').format(dateTime.toLocal());
  }

  static String formatRelativeDate(DateTime dateTime, {DateTime? now}) {
    final reference = (now ?? DateTime.now()).toLocal();
    final target = dateTime.toLocal();
    final diff = reference.difference(target);

    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return formatShortDate(target);
  }
}
