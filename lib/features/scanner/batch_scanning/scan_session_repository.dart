import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Represents a captured page waiting inside an active multi-page batch scan.
class BatchCapturedPage {
  const BatchCapturedPage({
    required this.filePath,
    required this.capturedAt,
    this.autoCaptured = false,
  });

  final String filePath;
  final DateTime capturedAt;
  final bool autoCaptured;
}

/// Preserves in-progress multi-page scanning sessions across route changes or
/// interruptions until the user taps Done or discards the batch.
class ScanSessionRepository extends Notifier<List<BatchCapturedPage>> {
  @override
  List<BatchCapturedPage> build() => const <BatchCapturedPage>[];

  void addPage(BatchCapturedPage page) {
    state = <BatchCapturedPage>[...state, page];
  }

  void removePageAt(int index) {
    if (index < 0 || index >= state.length) return;
    final next = List<BatchCapturedPage>.of(state)..removeAt(index);
    state = next;
  }

  void reorder(int oldIndex, int newIndex) {
    final next = List<BatchCapturedPage>.of(state);
    if (oldIndex < 0 || oldIndex >= next.length) return;
    var target = newIndex;
    if (oldIndex < target) target -= 1;
    final item = next.removeAt(oldIndex);
    next.insert(target.clamp(0, next.length), item);
    state = next;
  }

  void clear() {
    state = const <BatchCapturedPage>[];
  }
}

final scanSessionProvider =
    NotifierProvider<ScanSessionRepository, List<BatchCapturedPage>>(
      ScanSessionRepository.new,
    );
