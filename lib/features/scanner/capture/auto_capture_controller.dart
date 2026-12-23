import 'dart:typed_data';

import 'package:creative_scan/features/scanner/detection/document_detector.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

/// Explicit 8-state automatic capture state machine with stability timer,
/// duplicate-page prevention, and cooldown.
class AutoCaptureController {
  AutoCaptureController({
    this.stabilityWindow = const Duration(milliseconds: 950),
    this.cooldownDuration = const Duration(milliseconds: 1800),
    this.minSceneChangeDiff = 18.0,
  });

  final Duration stabilityWindow;
  final Duration cooldownDuration;
  final double minSceneChangeDiff;

  AutoCaptureState _state = AutoCaptureState.searching;
  DateTime? _stabilizeStart;
  DateTime _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Uint8List? _lastCapturedSignature;
  bool _awaitingSceneChange = false;
  double _progress = 0.0;

  AutoCaptureState get state => _state;
  double get stabilityProgress => _progress;
  bool get isAwaitingSceneChange => _awaitingSceneChange;

  /// Evaluates the current frame and returns `true` only when the state machine
  /// transitions into [AutoCaptureState.readyToCapture] and auto-capture should fire.
  bool evaluate({
    required DocumentBoundary? boundary,
    required CaptureQualityReport quality,
    required Uint8List sceneSignature,
    required DateTime now,
    required bool autoCaptureEnabled,
  }) {
    if (_state == AutoCaptureState.capturing ||
        _state == AutoCaptureState.processing) {
      return false;
    }

    if (now.isBefore(_cooldownUntil)) {
      _progress = 0.0;
      return false;
    }

    if (boundary == null) {
      _stabilizeStart = null;
      _progress = 0.0;
      _state = AutoCaptureState.searching;
      // Moving away from the previous page satisfies the scene-change requirement.
      if (_awaitingSceneChange) {
        _awaitingSceneChange = false;
      }
      return false;
    }

    // Duplicate-page guard: require a real scene change after auto-capture.
    if (_awaitingSceneChange && _lastCapturedSignature != null) {
      final diff = SmartDocumentDetector.signatureDifference(
        _lastCapturedSignature!,
        sceneSignature,
      );
      if (diff < minSceneChangeDiff) {
        _stabilizeStart = null;
        _progress = 0.0;
        _state = AutoCaptureState.documentDetected;
        return false;
      }
      _awaitingSceneChange = false;
    }

    if (!autoCaptureEnabled) {
      _stabilizeStart = null;
      _progress = 0.0;
      _state = quality.isReadyForAutoCapture
          ? AutoCaptureState.documentDetected
          : AutoCaptureState.documentDetected;
      return false;
    }

    if (!quality.isReadyForAutoCapture) {
      _stabilizeStart = null;
      _progress = 0.0;
      _state = AutoCaptureState.documentDetected;
      return false;
    }

    _stabilizeStart ??= now;
    final elapsedMs = now.difference(_stabilizeStart!).inMilliseconds;
    _progress = (elapsedMs / stabilityWindow.inMilliseconds).clamp(0.0, 1.0);
    _state = AutoCaptureState.stabilizing;

    if (elapsedMs >= stabilityWindow.inMilliseconds) {
      _state = AutoCaptureState.readyToCapture;
      _progress = 1.0;
      return true;
    }
    return false;
  }

  void markCapturing({Uint8List? sceneSignature}) {
    _state = AutoCaptureState.capturing;
    _stabilizeStart = null;
    if (sceneSignature != null) {
      _lastCapturedSignature = Uint8List.fromList(sceneSignature);
      _awaitingSceneChange = true;
    }
  }

  void markProcessing() {
    _state = AutoCaptureState.processing;
  }

  void markCompleted(DateTime now) {
    _state = AutoCaptureState.completed;
    _progress = 0.0;
    _cooldownUntil = now.add(cooldownDuration);
  }

  void markFailed(DateTime now) {
    _state = AutoCaptureState.failed;
    _progress = 0.0;
    _stabilizeStart = null;
    _cooldownUntil = now.add(const Duration(milliseconds: 900));
  }

  void reset() {
    _state = AutoCaptureState.searching;
    _stabilizeStart = null;
    _progress = 0.0;
    _awaitingSceneChange = false;
    _lastCapturedSignature = null;
    _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);
  }
}
