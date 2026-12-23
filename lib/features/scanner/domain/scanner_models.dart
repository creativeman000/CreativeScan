import 'dart:math' as math;

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';

/// Ordered, validated four-corner document boundary in normalized `[0..1]` space.
/// Order is strictly clockwise: topLeft, topRight, bottomRight, bottomLeft.
class DocumentBoundary {
  const DocumentBoundary({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  factory DocumentBoundary.fromQuad(DocumentQuad quad) {
    return orderCornersClockwise(<NormalizedPoint>[
      quad.topLeft,
      quad.topRight,
      quad.bottomRight,
      quad.bottomLeft,
    ]);
  }

  static const DocumentBoundary fullFrame = DocumentBoundary(
    topLeft: NormalizedPoint(0.05, 0.05),
    topRight: NormalizedPoint(0.95, 0.05),
    bottomRight: NormalizedPoint(0.95, 0.95),
    bottomLeft: NormalizedPoint(0.05, 0.95),
  );

  static const DocumentBoundary exactFullImage = DocumentBoundary(
    topLeft: NormalizedPoint(0.0, 0.0),
    topRight: NormalizedPoint(1.0, 0.0),
    bottomRight: NormalizedPoint(1.0, 1.0),
    bottomLeft: NormalizedPoint(0.0, 1.0),
  );

  final NormalizedPoint topLeft;
  final NormalizedPoint topRight;
  final NormalizedPoint bottomRight;
  final NormalizedPoint bottomLeft;

  List<NormalizedPoint> get corners => <NormalizedPoint>[
    topLeft,
    topRight,
    bottomRight,
    bottomLeft,
  ];

  DocumentQuad toQuad() => DocumentQuad(
    topLeft: topLeft,
    topRight: topRight,
    bottomRight: bottomRight,
    bottomLeft: bottomLeft,
  );

  /// Computes normalized polygon area using the shoelace formula.
  double get area {
    final pts = corners;
    var sum = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % 4];
      sum += a.x * b.y - b.x * a.y;
    }
    return sum.abs() * 0.5;
  }

  /// Minimum Euclidean length among the 4 normalized edges.
  double get minEdgeLength {
    final pts = corners;
    var minLen = double.infinity;
    for (var i = 0; i < 4; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % 4];
      final len = math.sqrt(
        (b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y),
      );
      if (len < minLen) minLen = len;
    }
    return minLen;
  }

  /// Natural width / height aspect ratio calculated from opposing edge lengths.
  double get aspectRatio {
    double dist(NormalizedPoint a, NormalizedPoint b) =>
        math.sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y));
    final w = math.max(dist(topLeft, topRight), dist(bottomLeft, bottomRight));
    final h = math.max(dist(topLeft, bottomLeft), dist(topRight, bottomRight));
    return h <= 1e-6 ? 1.0 : (w / h);
  }

  /// True if all 4 corners are pairwise separated by at least [minDistance].
  bool hasDistinctCorners({double minDistance = 0.025}) {
    final pts = corners;
    for (var i = 0; i < 4; i++) {
      for (var j = i + 1; j < 4; j++) {
        final dx = pts[i].x - pts[j].x;
        final dy = pts[i].y - pts[j].y;
        if (dx * dx + dy * dy < minDistance * minDistance) {
          return false;
        }
      }
    }
    return true;
  }

  /// True if opposite edges intersect (bowtie / hourglass polygon).
  bool get isSelfIntersecting {
    bool segIntersect(
      NormalizedPoint p1,
      NormalizedPoint p2,
      NormalizedPoint p3,
      NormalizedPoint p4,
    ) {
      double orient(NormalizedPoint a, NormalizedPoint b, NormalizedPoint c) =>
          (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
      final o1 = orient(p1, p2, p3);
      final o2 = orient(p1, p2, p4);
      final o3 = orient(p3, p4, p1);
      final o4 = orient(p3, p4, p2);
      return ((o1 > 0 && o2 < 0) || (o1 < 0 && o2 > 0)) &&
          ((o3 > 0 && o4 < 0) || (o3 < 0 && o4 > 0));
    }

    return segIntersect(topLeft, topRight, bottomRight, bottomLeft) ||
        segIntersect(topRight, bottomRight, bottomLeft, topLeft);
  }

  /// True if all 4 corners lie inside `[margin .. 1 - margin]`.
  bool allCornersVisible({double margin = 0.015}) {
    for (final p in corners) {
      if (p.x < margin ||
          p.x > 1.0 - margin ||
          p.y < margin ||
          p.y > 1.0 - margin) {
        return false;
      }
    }
    return true;
  }

  /// True when the quad has distinct corners, non-trivial area, no
  /// self-intersection, and is strictly convex.
  bool get isConvexAndValid {
    if (area < 0.015) return false;
    if (!hasDistinctCorners(minDistance: 0.02)) return false;
    if (isSelfIntersecting) return false;

    final pts = corners;
    double cross(NormalizedPoint o, NormalizedPoint a, NormalizedPoint b) {
      return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
    }

    var positive = 0;
    var negative = 0;
    for (var i = 0; i < 4; i++) {
      final c = cross(pts[i], pts[(i + 1) % 4], pts[(i + 2) % 4]);
      if (c > 1e-5) positive++;
      if (c < -1e-5) negative++;
    }
    return (positive == 4 && negative == 0) || (negative == 4 && positive == 0);
  }

  /// Axis-aligned bounding-box IoU for fast duplicate-candidate suppression.
  double boundingBoxIou(DocumentBoundary other) {
    (double, double, double, double) bounds(DocumentBoundary b) {
      final xs = b.corners.map((p) => p.x);
      final ys = b.corners.map((p) => p.y);
      return (
        xs.reduce(math.min),
        ys.reduce(math.min),
        xs.reduce(math.max),
        ys.reduce(math.max),
      );
    }

    final a = bounds(this);
    final b = bounds(other);
    final ix0 = math.max(a.$1, b.$1);
    final iy0 = math.max(a.$2, b.$2);
    final ix1 = math.min(a.$3, b.$3);
    final iy1 = math.min(a.$4, b.$4);
    final inter = math.max(0.0, ix1 - ix0) * math.max(0.0, iy1 - iy0);
    if (inter <= 0) return 0.0;
    final areaA = (a.$3 - a.$1) * (a.$4 - a.$2);
    final areaB = (b.$3 - b.$1) * (b.$4 - b.$2);
    final union = areaA + areaB - inter;
    return union <= 0 ? 0.0 : inter / union;
  }

  /// Maximum corner displacement between this boundary and [other].
  double maxCornerDelta(DocumentBoundary other) {
    double dist(NormalizedPoint a, NormalizedPoint b) {
      final dx = a.x - b.x;
      final dy = a.y - b.y;
      return math.sqrt(dx * dx + dy * dy);
    }

    return math.max(
      math.max(dist(topLeft, other.topLeft), dist(topRight, other.topRight)),
      math.max(
        dist(bottomRight, other.bottomRight),
        dist(bottomLeft, other.bottomLeft),
      ),
    );
  }

  /// Linearly interpolates corners toward [target] for smooth tracking.
  DocumentBoundary lerpTo(DocumentBoundary target, double t) {
    NormalizedPoint lp(NormalizedPoint a, NormalizedPoint b) =>
        NormalizedPoint(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
    return DocumentBoundary(
      topLeft: lp(topLeft, target.topLeft),
      topRight: lp(topRight, target.topRight),
      bottomRight: lp(bottomRight, target.bottomRight),
      bottomLeft: lp(bottomLeft, target.bottomLeft),
    );
  }

  /// Orders any 4 corner points clockwise into `[TL, TR, BR, BL]`.
  ///
  /// Uses centroid polar-angle sorting rather than sum/diff extrema alone so
  /// heavily rotated (`~45 deg`) or strongly skewed quads never collapse two
  /// corners onto the same point.
  static DocumentBoundary orderCornersClockwise(List<NormalizedPoint> points) {
    assert(points.length == 4, 'Expected exactly 4 corner points.');
    final cx = (points[0].x + points[1].x + points[2].x + points[3].x) * 0.25;
    final cy = (points[0].y + points[1].y + points[2].y + points[3].y) * 0.25;

    final sorted = List<NormalizedPoint>.from(points)
      ..sort((a, b) {
        final angA = math.atan2(a.y - cy, a.x - cx);
        final angB = math.atan2(b.y - cy, b.x - cx);
        return angA.compareTo(angB);
      });

    // Anchor at the vertex closest to the top-left origin (0, 0).
    var tlIndex = 0;
    var bestScore = double.infinity;
    for (var i = 0; i < 4; i++) {
      final score = sorted[i].x + sorted[i].y;
      if (score < bestScore) {
        bestScore = score;
        tlIndex = i;
      }
    }

    return DocumentBoundary(
      topLeft: sorted[tlIndex],
      topRight: sorted[(tlIndex + 1) % 4],
      bottomRight: sorted[(tlIndex + 2) % 4],
      bottomLeft: sorted[(tlIndex + 3) % 4],
    );
  }

  /// Backward-compatible alias for [orderCornersClockwise].
  static DocumentBoundary orderCorners(List<NormalizedPoint> points) {
    return orderCornersClockwise(points);
  }
}

/// Candidate document region produced by a detection strategy.
class DocumentCandidate {
  const DocumentCandidate({
    required this.boundary,
    required this.score,
    required this.edgeSupport,
    required this.rectangularity,
    required this.strategy,
    this.isPartial = false,
    this.cornerConfidence = 0.0,
    this.aspectPlausibility = 1.0,
    this.boundaryVisibility = 1.0,
    this.convexityScore = 1.0,
  });

  final DocumentBoundary boundary;
  final double score; // 0..1 weighted overall confidence
  final double edgeSupport; // 0..1 edge continuity along tilted normals
  final double rectangularity; // 0..1 region fill ratio
  final String
  strategy; // 'otsu_paper' | 'dark_on_light_fallback' | 'adaptive_shadow' | 'sobel_canny'
  final bool isPartial;
  final double cornerConfidence; // 0..1 corner angle & sharpness plausibility
  final double
  aspectPlausibility; // 0..1 soft aspect-ratio feature (never hard-rejects)
  final double
  boundaryVisibility; // 0..1 fraction of corners clearly inside frame
  final double convexityScore; // 0..1 geometric convexity plausibility
}

/// Single prioritized quality guidance message shown in the scanner UI.
enum QualityGuidance {
  searching('Place document in view'),
  moveCloser('Move closer'),
  keepCornersVisible('Keep all corners visible'),
  improveLighting('Improve lighting'),
  reduceGlare('Reduce glare'),
  holdSteady('Hold steady'),
  documentDetected('Document detected'),
  readyToScan('Ready to scan');

  const QualityGuidance(this.message);
  final String message;
}

/// Estimated frame quality metrics (never logs document content).
class CaptureQualityReport {
  const CaptureQualityReport({
    required this.sharpness,
    required this.meanLuma,
    required this.glareRatio,
    required this.documentAreaRatio,
    required this.allCornersVisible,
    required this.isSharpEnough,
    required this.isExposureAcceptable,
    required this.isGlareAcceptable,
    required this.isSizeAcceptable,
    required this.isStable,
    required this.guidance,
  });

  final double sharpness;
  final double meanLuma;
  final double glareRatio;
  final double documentAreaRatio;
  final bool allCornersVisible;
  final bool isSharpEnough;
  final bool isExposureAcceptable;
  final bool isGlareAcceptable;
  final bool isSizeAcceptable;
  final bool isStable;
  final QualityGuidance guidance;

  bool get isReadyForAutoCapture =>
      allCornersVisible &&
      isSharpEnough &&
      isExposureAcceptable &&
      isGlareAcceptable &&
      isSizeAcceptable &&
      isStable;
}

/// Auto-capture state machine states.
enum AutoCaptureState {
  searching,
  documentDetected,
  stabilizing,
  readyToCapture,
  capturing,
  processing,
  completed,
  failed,
}

/// Lightweight privacy-safe performance snapshot (no document pixels/text).
class DetectionMetrics {
  const DetectionMetrics({
    required this.frameWidth,
    required this.frameHeight,
    required this.processingMs,
    required this.droppedFrames,
  });

  final int frameWidth;
  final int frameHeight;
  final double processingMs;
  final int droppedFrames;
}
