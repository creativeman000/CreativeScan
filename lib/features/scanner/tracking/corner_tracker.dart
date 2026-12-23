import 'dart:collection';
import 'dart:math' as math;

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

/// Tracks rolling corner-movement variance to evaluate live capture stability.
class StabilityAnalyzer {
  StabilityAnalyzer({
    this.windowSize = 5,
    this.maxMeanDelta = 0.032,
    this.maxPeakDelta = 0.055,
  });

  final int windowSize;
  final double maxMeanDelta;
  final double maxPeakDelta;

  final Queue<double> _recentDeltas = Queue<double>();

  void recordDelta(double delta) {
    _recentDeltas.addLast(delta);
    while (_recentDeltas.length > windowSize) {
      _recentDeltas.removeFirst();
    }
  }

  double get meanDelta {
    if (_recentDeltas.isEmpty) return 0.0;
    var sum = 0.0;
    for (final d in _recentDeltas) {
      sum += d;
    }
    return sum / _recentDeltas.length;
  }

  double get stabilityScore {
    if (_recentDeltas.isEmpty) return 0.0;
    return (1.0 - (meanDelta / (maxPeakDelta * 1.6))).clamp(0.0, 1.0);
  }

  bool get isStable {
    if (_recentDeltas.length < math.min(2, windowSize)) return false;
    var peak = 0.0;
    for (final d in _recentDeltas) {
      if (d > peak) peak = d;
    }
    return meanDelta <= maxMeanDelta && peak <= maxPeakDelta;
  }

  void reset() => _recentDeltas.clear();
}

/// Temporally filters detected document boundaries to eliminate flickering,
/// corner jitter, and jumping between unrelated background objects.
///
/// Features:
/// - Adaptive EMA smoothing (tight damping when nearly still, responsive when panning)
/// - Miss-frame hysteresis
/// - Outlier jump rejection (requires repeated consistent detection)
/// - Rolling stability analyzer & temporal confidence score
/// - Manual override lock so user-dragged corners are never overwritten
class CornerTracker {
  CornerTracker({
    this.smoothingAlpha = 0.38,
    this.maxMissFrames = 3,
    this.stableCornerThreshold = 0.042,
    this.outlierJumpThreshold = 0.28,
    this.edgeSnapThreshold = 0.014,
  });

  final double smoothingAlpha;
  final int maxMissFrames;
  final double stableCornerThreshold;
  final double outlierJumpThreshold;
  final double edgeSnapThreshold;

  final StabilityAnalyzer _stability = StabilityAnalyzer();

  DocumentBoundary? _tracked;
  DocumentBoundary? _manualOverride;
  int _missedFrames = 0;
  int _pendingOutlierFrames = 0;
  int _consecutiveHits = 0;
  double _lastDelta = 0.0;

  DocumentBoundary? get currentBoundary => _manualOverride ?? _tracked;
  double get lastCornerDelta => _lastDelta;
  bool get hasManualOverride => _manualOverride != null;
  double get temporalConfidence =>
      (_consecutiveHits / 6.0).clamp(0.0, 1.0) *
      (0.5 + 0.5 * _stability.stabilityScore);
  bool get isStable {
    if (_manualOverride != null) return true;
    return _tracked != null &&
        _lastDelta <= stableCornerThreshold &&
        (_stability.isStable || _consecutiveHits >= 2 && _lastDelta <= 0.025);
  }

  /// Locks a user-adjusted boundary so live updates do not overwrite it.
  void setManualOverride(DocumentBoundary boundary) {
    _manualOverride = boundary;
    _tracked = boundary;
  }

  void clearManualOverride() {
    _manualOverride = null;
  }

  /// Updates the tracker with the newest detection candidate (or `null`).
  DocumentBoundary? update(DocumentCandidate? candidate) {
    if (_manualOverride != null) return _manualOverride;

    if (candidate == null) {
      _missedFrames++;
      _consecutiveHits = math.max(0, _consecutiveHits - 1);
      if (_missedFrames > maxMissFrames) {
        reset();
      }
      return _tracked;
    }

    _missedFrames = 0;
    _consecutiveHits++;
    final incoming = _snapToEdgesIfClose(
      DocumentBoundary.orderCornersClockwise(candidate.boundary.corners),
    );

    if (_tracked == null) {
      _tracked = incoming;
      _lastDelta = 0.0;
      _pendingOutlierFrames = 0;
      _stability.recordDelta(0.0);
      return _tracked;
    }

    final delta = _tracked!.maxCornerDelta(incoming);
    _lastDelta = delta;

    // Ignore one-frame wild jumps to unrelated objects; accept only if repeated.
    if (delta > outlierJumpThreshold && _pendingOutlierFrames < 2) {
      _pendingOutlierFrames++;
      return _tracked;
    }

    _pendingOutlierFrames = 0;
    _stability.recordDelta(delta);

    // Stronger smoothing when steady; quicker catch-up when moving the phone.
    final adaptiveAlpha = delta > 0.12
        ? 0.68
        : delta < 0.015
        ? 0.24
        : smoothingAlpha;
    _tracked = _tracked!.lerpTo(incoming, adaptiveAlpha);
    return _tracked;
  }

  /// Gently snaps nearly-edge-aligned corners onto frame border lines to avoid
  /// tiny slivers on tight full-page scans.
  DocumentBoundary _snapToEdgesIfClose(DocumentBoundary b) {
    NormalizedPoint snap(NormalizedPoint p) {
      var x = p.x;
      var y = p.y;
      if (x < edgeSnapThreshold) x = 0.0;
      if (x > 1.0 - edgeSnapThreshold) x = 1.0;
      if (y < edgeSnapThreshold) y = 0.0;
      if (y > 1.0 - edgeSnapThreshold) y = 1.0;
      return NormalizedPoint(x, y);
    }

    return DocumentBoundary(
      topLeft: snap(b.topLeft),
      topRight: snap(b.topRight),
      bottomRight: snap(b.bottomRight),
      bottomLeft: snap(b.bottomLeft),
    );
  }

  void reset() {
    _tracked = null;
    _manualOverride = null;
    _missedFrames = 0;
    _pendingOutlierFrames = 0;
    _consecutiveHits = 0;
    _lastDelta = 0.0;
    _stability.reset();
  }
}
