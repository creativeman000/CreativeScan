import 'dart:math' as math;
import 'dart:typed_data';

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/detection/contour_extractor.dart';
import 'package:creative_scan/features/scanner/detection/edge_detection.dart';
import 'package:creative_scan/features/scanner/detection/preprocessing.dart';
import 'package:creative_scan/features/scanner/domain/detection_config.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

/// Frame passed to [DocumentDetector] (lightweight grayscale buffer).
class GrayscaleFrame {
  const GrayscaleFrame({
    required this.pixels,
    required this.width,
    required this.height,
  });

  final Uint8List pixels;
  final int width;
  final int height;
}

/// Abstract detector interface decoupled from Flutter UI & camera plugins.
abstract interface class DocumentDetector {
  List<DocumentCandidate> detectCandidates(GrayscaleFrame frame);
  DocumentCandidate? detectBest(GrayscaleFrame frame);
}

/// Universal Free-Format Document Detector (Creative Scan V4 P1).
///
/// Supports arbitrary rectangular documents — A3, A4, A5, A6, Letter, Legal,
/// receipts, newspapers, notebooks, certificates, visiting cards, ID cards,
/// and custom proportions — without hardcoded A4 aspect-ratio rejection.
///
/// Pipeline:
/// 1. Preprocessing (Gaussian blur, optional contrast & illumination norm).
/// 2. Independently configurable multi-strategy detection:
///    - `otsu_paper` (bright paper on darker background)
///    - `dark_on_light_fallback` (dark/colored doc on bright desk)
///    - `adaptive_shadow` (integral-image local threshold for uneven shadows)
///    - `sobel_canny` (NMS + hysteresis edges + enclosed region fill)
/// 3. Connected-component extraction + convex hull + `approxPolyDP` 4-corner
///    quadrilateral fitting + subpixel gradient corner refinement.
/// 4. Strict geometric validation (4 distinct corners, convexity, non-zero
///    area, minimum edge length, no self-intersection).
/// 5. Weighted adaptive scoring where **aspect ratio is a soft feature only**
///    and edge continuity is sampled along tilted edge normals.
class SmartDocumentDetector implements DocumentDetector {
  const SmartDocumentDetector({this.config = const DetectionConfig()});

  final DetectionConfig config;

  /// Converts a CameraX YUV420 Y-plane directly into a compact portrait
  /// [GrayscaleFrame] preserving native sensor aspect ratio.
  static GrayscaleFrame fromLumaPlane({
    required Uint8List yBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    int sensorRotation = 90,
    int maxLongEdge = 72,
  }) {
    final down = GrayscalePreprocessor.downsampleLumaPlane(
      yBytes: yBytes,
      width: width,
      height: height,
      bytesPerRow: bytesPerRow,
      sensorRotation: sensorRotation,
      maxLongEdge: maxLongEdge,
    );
    return GrayscaleFrame(
      pixels: down.pixels,
      width: down.width,
      height: down.height,
    );
  }

  /// Downscales a decoded full-resolution image (with EXIF orientation baked).
  static GrayscaleFrame fromImageBytes(
    Uint8List imageBytes, {
    int maxLongEdge = 160,
  }) {
    final down = GrayscalePreprocessor.downsampleImageBytes(
      imageBytes,
      maxLongEdge: maxLongEdge,
    );
    return GrayscaleFrame(
      pixels: down.pixels,
      width: down.width,
      height: down.height,
    );
  }

  /// Computes a compact 64-byte mean-luma signature for duplicate detection.
  static Uint8List computeSceneSignature(GrayscaleFrame frame) {
    final out = Uint8List(64);
    if (frame.width < 8 || frame.height < 8) return out;
    for (var gy = 0; gy < 8; gy++) {
      for (var gx = 0; gx < 8; gx++) {
        final sx = ((gx + 0.5) * frame.width / 8).floor().clamp(
          0,
          frame.width - 1,
        );
        final sy = ((gy + 0.5) * frame.height / 8).floor().clamp(
          0,
          frame.height - 1,
        );
        out[gy * 8 + gx] = frame.pixels[sy * frame.width + sx];
      }
    }
    return out;
  }

  /// Mean absolute difference (`0..255`) between two scene signatures.
  static double signatureDifference(Uint8List a, Uint8List b) {
    if (a.isEmpty || b.isEmpty || a.length != b.length) return 255;
    var sum = 0;
    for (var i = 0; i < a.length; i++) {
      sum += (a[i] - b[i]).abs();
    }
    return sum / a.length;
  }

  /// Runs the full detection pipeline and returns structured confidence,
  /// candidate list, latency, and manual-crop fallback decision.
  DetectionResult detect(GrayscaleFrame frame) {
    final sw = Stopwatch()..start();
    if (config.mode == DetectionMode.manualCrop ||
        config.mode == DetectionMode.fullImage) {
      sw.stop();
      return DetectionResult(
        bestCandidate: null,
        candidates: const <DocumentCandidate>[],
        latencyMs: sw.elapsedMicroseconds / 1000.0,
        fallbackToManualCrop: true,
        mode: config.mode,
        reason: 'Manual crop mode selected',
      );
    }

    final candidates = detectCandidates(frame);
    sw.stop();
    if (candidates.isEmpty) {
      return DetectionResult(
        bestCandidate: null,
        candidates: const <DocumentCandidate>[],
        latencyMs: sw.elapsedMicroseconds / 1000.0,
        fallbackToManualCrop: true,
        mode: config.mode,
        reason: 'No confident rectangular document boundary found',
      );
    }

    final best = candidates.first;
    final reliable = best.score >= config.minConfidence;
    return DetectionResult(
      bestCandidate: reliable ? best : null,
      candidates: candidates,
      latencyMs: sw.elapsedMicroseconds / 1000.0,
      fallbackToManualCrop: !reliable,
      mode: config.mode,
      reason: reliable ? null : 'Detection confidence below threshold',
    );
  }

  @override
  DocumentCandidate? detectBest(GrayscaleFrame frame) {
    final candidates = detectCandidates(frame);
    if (candidates.isEmpty) return null;
    final best = candidates.first;
    return best.score >= config.minConfidence ? best : null;
  }

  @override
  List<DocumentCandidate> detectCandidates(GrayscaleFrame frame) {
    final w = frame.width;
    final h = frame.height;
    if (w < 28 || h < 28 || frame.pixels.length < w * h) {
      return const <DocumentCandidate>[];
    }

    // 1. Preprocessing: Gaussian noise suppression + contrast & Sobel field.
    final blurred = GrayscalePreprocessor.gaussianBlur3x3(frame.pixels, w, h);
    final rawOtsu = EdgeDetector.computeOtsu(blurred);
    // Reject near-flat frames early (blank walls, uniform ceilings, lens cover).
    if (rawOtsu.contrastGap < config.minContrastGap * 0.7) {
      return const <DocumentCandidate>[];
    }

    final stretched = GrayscalePreprocessor.normalizeContrast(blurred);
    final sobel = EdgeDetector.computeSobel(blurred, w, h);
    final total = w * h;
    final minArea = math.max(24, (total * config.minAreaRatio).round());
    final maxArea = (total * config.maxAreaRatio).round();

    final collected = <DocumentCandidate>[];

    // 2A. Strategy: Otsu bright foreground (white/cream/pastel paper, receipts).
    if (config.strategies.contains(EdgeDetectionStrategy.otsuBright) &&
        rawOtsu.contrastGap >= config.minContrastGap &&
        rawOtsu.meanFg >= 88) {
      final thresh = (rawOtsu.threshold - 4).clamp(40, 240);
      final mask = _buildBinaryMask(blurred, thresh, brightForeground: true);
      collected.addAll(
        _evaluateMask(
          mask: mask,
          gray: blurred,
          sobel: sobel,
          w: w,
          h: h,
          minArea: minArea,
          maxArea: maxArea,
          sign: 1.0,
          contrastRef: rawOtsu.contrastGap,
          strategy: EdgeDetectionStrategy.otsuBright.id,
        ),
      );
    }

    // 2B. Strategy: Otsu dark foreground (colored/dark ID cards or books on light desk).
    if (config.strategies.contains(EdgeDetectionStrategy.otsuDark) &&
        rawOtsu.contrastGap >= config.minContrastGap &&
        rawOtsu.meanBg <= 178 &&
        rawOtsu.meanFg >= 120) {
      final thresh = (rawOtsu.threshold + 4).clamp(30, 225);
      final mask = _buildBinaryMask(blurred, thresh, brightForeground: false);
      collected.addAll(
        _evaluateMask(
          mask: mask,
          gray: blurred,
          sobel: sobel,
          w: w,
          h: h,
          minArea: minArea,
          maxArea: maxArea,
          sign: -1.0,
          contrastRef: rawOtsu.contrastGap,
          strategy: EdgeDetectionStrategy.otsuDark.id,
        ),
      );
    }

    // 2C. Strategy: Illumination-normalized adaptive threshold (uneven shadows,
    // notebooks, newspapers on dim/gradient desks).
    if (config.strategies.contains(EdgeDetectionStrategy.adaptiveThreshold) &&
        config.enableIlluminationNormalization) {
      final illum = GrayscalePreprocessor.normalizeIllumination(blurred, w, h);
      final adaptiveBright = EdgeDetector.adaptiveThresholdMask(
        illum,
        w,
        h,
        offset: 8,
        brightForeground: true,
      );
      collected.addAll(
        _evaluateMask(
          mask: adaptiveBright,
          gray: stretched,
          sobel: sobel,
          w: w,
          h: h,
          minArea: minArea,
          maxArea: maxArea,
          sign: 0.0, // Sign-agnostic gradient continuity check.
          contrastRef: math.max(rawOtsu.contrastGap, 32.0),
          strategy: EdgeDetectionStrategy.adaptiveThreshold.id,
        ),
      );
    }

    // 2D. Strategy: Canny-style NMS + hysteresis edges + enclosed region fill
    // (colored paper on desks of similar luminance).
    if (config.strategies.contains(EdgeDetectionStrategy.sobelCanny) &&
        sobel.maxMagnitude >= 36.0) {
      final edges = EdgeDetector.cannyEdges(sobel);
      final enclosed = ContourExtractor.fillEnclosedFromEdges(edges, w, h);
      collected.addAll(
        _evaluateMask(
          mask: enclosed,
          gray: stretched,
          sobel: sobel,
          w: w,
          h: h,
          minArea: minArea,
          maxArea: maxArea,
          sign: 0.0,
          contrastRef: math.max(rawOtsu.contrastGap, 30.0),
          strategy: EdgeDetectionStrategy.sobelCanny.id,
        ),
      );
    }

    if (collected.isEmpty) return const <DocumentCandidate>[];

    // Sort descending by weighted confidence score and deduplicate by IoU.
    collected.sort((a, b) => b.score.compareTo(a.score));
    final unique = <DocumentCandidate>[];
    for (final c in collected) {
      final overlaps = unique.any(
        (kept) => kept.boundary.boundingBoxIou(c.boundary) > 0.72,
      );
      if (!overlaps) unique.add(c);
    }
    return unique;
  }

  List<DocumentCandidate> _evaluateMask({
    required Uint8List mask,
    required Uint8List gray,
    required SobelField sobel,
    required int w,
    required int h,
    required int minArea,
    required int maxArea,
    required double sign,
    required double contrastRef,
    required String strategy,
  }) {
    var refinedMask = mask;
    if (config.enableMorphClose) {
      refinedMask = EdgeDetector.morphClose(refinedMask, w, h);
    }
    if (config.enableMorphOpen) {
      refinedMask = EdgeDetector.morphOpen(refinedMask, w, h);
    }

    final regions = ContourExtractor.findRegions(
      refinedMask,
      w,
      h,
      minArea: minArea,
      maxArea: maxArea,
    );
    if (regions.isEmpty) return const <DocumentCandidate>[];

    final out = <DocumentCandidate>[];
    final total = w * h;
    final perimeter = 2.0 * (w + h);

    for (final region in regions) {
      // Avoid locking onto the full camera frame / wall bleeding across borders.
      final borderRatio = region.borderTouchCount / perimeter;
      if (borderRatio > config.maxBorderTouchRatio) continue;

      final areaRatio = region.area / total;
      if (areaRatio >= 0.94 && borderRatio > 0.45) continue;

      // Rectangularity check against axis-aligned bounding box (relaxed for
      // rotated sheets: a 45°-rotated square fills ~0.50 of its AABB!).
      if (region.rectangularity < config.minRectangularity) continue;

      var boundary = ContourExtractor.fitQuadrilateral(region.boundary, w, h);
      if (boundary == null) continue;

      if (config.enableSubpixelRefinement) {
        boundary = ContourExtractor.refineCornersSubpixel(
          boundary: boundary,
          sobel: sobel,
          searchRadius: 2,
        );
      }

      final candidate = _scoreCandidate(
        boundary: boundary,
        regionAreaRatio: areaRatio,
        regionRect: region.rectangularity,
        gray: gray,
        sobel: sobel,
        w: w,
        h: h,
        sign: sign,
        contrastRef: contrastRef,
        strategy: strategy,
      );
      if (candidate != null) out.add(candidate);
    }
    return out;
  }

  DocumentCandidate? _scoreCandidate({
    required DocumentBoundary boundary,
    required double regionAreaRatio,
    required double regionRect,
    required Uint8List gray,
    required SobelField sobel,
    required int w,
    required int h,
    required double sign,
    required double contrastRef,
    required String strategy,
  }) {
    // 1. Strict geometric validation (NO hard aspect-ratio rejection!).
    if (!boundary.isConvexAndValid) return null;
    if (boundary.minEdgeLength < config.minEdgeLengthNormalized) return null;

    // 2. Orthogonal edge-continuity support sampled along each tilted normal.
    final minStep = math.max(10.0, contrastRef * 0.24);
    final edges = <(NormalizedPoint, NormalizedPoint)>[
      (boundary.topLeft, boundary.topRight),
      (boundary.topRight, boundary.bottomRight),
      (boundary.bottomRight, boundary.bottomLeft),
      (boundary.bottomLeft, boundary.topLeft),
    ];

    var edgeSum = 0.0;
    var supportedCount = 0;
    for (final (a, b) in edges) {
      final support = _tiltedEdgeContinuity(
        gray: gray,
        sobel: sobel,
        w: w,
        h: h,
        a: a,
        b: b,
        minStep: minStep,
        sign: sign,
      );
      edgeSum += support;
      if (support >= 0.48) supportedCount++;
    }
    final edgeSupport = edgeSum / 4.0;
    if (supportedCount < 3 && edgeSupport < config.minEdgeSupport) return null;

    // 3. Quad fill rectangularity: how cleanly the region matches the fitted quad.
    final quadArea = boundary.area.clamp(1e-4, 1.0);
    final quadFitRatio = (regionAreaRatio / quadArea).clamp(0.0, 1.35);
    final fitScore = (1.0 - (1.0 - quadFitRatio).abs() * 1.1).clamp(0.0, 1.0);
    final combinedRect = (fitScore * 0.65 + regionRect.clamp(0.0, 1.0) * 0.35);

    // 4. Universal soft area curve (no 0.45 bias — flat plateau 0.08..0.85!).
    final double areaScore;
    if (quadArea < 0.08) {
      areaScore = (quadArea / 0.08).clamp(0.25, 1.0);
    } else if (quadArea <= 0.85) {
      areaScore = 1.0;
    } else {
      areaScore = (1.0 - (quadArea - 0.85) * 4.0).clamp(0.2, 1.0);
    }

    // 5. Soft aspect-ratio plausibility feature (NEVER rejects arbitrary ratios!).
    final aspect = boundary.aspectRatio;
    final normAspect = aspect >= 1.0 ? aspect : (1.0 / math.max(1e-4, aspect));
    final double aspectPlausibility;
    if (normAspect <= 3.0) {
      aspectPlausibility =
          1.0; // Covers A3/A4/A5/Letter/Legal/ID/Cards/Notebooks/Receipts.
    } else if (normAspect <= 6.0) {
      aspectPlausibility = (1.0 - (normAspect - 3.0) * 0.16).clamp(0.5, 1.0);
    } else {
      aspectPlausibility = 0.4;
    }

    // 6. Corner plausibility (gentle score favoring realistic interior angles).
    final cornerConfidence = _computeCornerConfidence(boundary);

    // 7. Boundary visibility (all 4 corners clearly inside frame).
    final visibleCorners = boundary.corners
        .where(
          (p) => p.x >= 0.015 && p.x <= 0.985 && p.y >= 0.015 && p.y <= 0.985,
        )
        .length;
    final boundaryVisibility = visibleCorners / 4.0;

    // 8. Weighted adaptive score.
    final score =
        (combinedRect * 0.28 +
                edgeSupport * 0.30 +
                areaScore * 0.12 +
                cornerConfidence * 0.12 +
                aspectPlausibility * 0.08 +
                boundaryVisibility * 0.10)
            .clamp(0.0, 1.0);

    return DocumentCandidate(
      boundary: boundary,
      score: score,
      edgeSupport: edgeSupport,
      rectangularity: combinedRect,
      strategy: strategy,
      isPartial: visibleCorners < 4,
      cornerConfidence: cornerConfidence,
      aspectPlausibility: aspectPlausibility,
      boundaryVisibility: boundaryVisibility,
      convexityScore: 1.0,
    );
  }

  /// Measures edge continuity along an arbitrary (possibly rotated/skewed) edge
  /// using its outward unit normal plus Sobel gradient magnitude.
  static double _tiltedEdgeContinuity({
    required Uint8List gray,
    required SobelField sobel,
    required int w,
    required int h,
    required NormalizedPoint a,
    required NormalizedPoint b,
    required double minStep,
    required double sign,
  }) {
    final dx = (b.x - a.x) * (w - 1);
    final dy = (b.y - a.y) * (h - 1);
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 2.0) return 0.0;

    // Outward normal for clockwise winding in image coordinates (+Y down).
    final nx = dy / len;
    final ny = -dx / len;

    const samples = 9;
    var hits = 0.0;
    for (var i = 1; i <= samples; i++) {
      final t = i / (samples + 1);
      final px = (a.x + (b.x - a.x) * t) * (w - 1);
      final py = (a.y + (b.y - a.y) * t) * (h - 1);

      final inX = (px - nx * 2.0).round().clamp(0, w - 1);
      final inY = (py - ny * 2.0).round().clamp(0, h - 1);
      final exX = (px + nx * 2.5).round().clamp(0, w - 1);
      final exY = (py + ny * 2.5).round().clamp(0, h - 1);

      final step = (gray[inY * w + inX] - gray[exY * w + exX]).toDouble();
      final directionalHit = sign == 0.0
          ? step.abs() >= minStep
          : (step * sign) >= minStep;

      final sx = px.round().clamp(1, w - 2);
      final sy = py.round().clamp(1, h - 2);
      final gradHit = sobel.magnitude[sy * w + sx] >= minStep * 1.4;

      if (directionalHit && gradHit) {
        hits += 1.0;
      } else if (directionalHit || gradHit) {
        hits += 0.65;
      }
    }
    return (hits / samples).clamp(0.0, 1.0);
  }

  /// Evaluates interior corner angles: realistic perspective quads stay near
  /// 40°–140° rather than needle-thin triangles.
  static double _computeCornerConfidence(DocumentBoundary b) {
    final pts = b.corners;
    var scoreSum = 0.0;
    for (var i = 0; i < 4; i++) {
      final prev = pts[(i + 3) % 4];
      final cur = pts[i];
      final next = pts[(i + 1) % 4];
      final v1x = prev.x - cur.x;
      final v1y = prev.y - cur.y;
      final v2x = next.x - cur.x;
      final v2y = next.y - cur.y;
      final m1 = math.sqrt(v1x * v1x + v1y * v1y);
      final m2 = math.sqrt(v2x * v2x + v2y * v2y);
      if (m1 < 1e-5 || m2 < 1e-5) continue;
      final cosAngle = ((v1x * v2x + v1y * v2y) / (m1 * m2)).clamp(-1.0, 1.0);
      // Ideal right angle -> cosAngle == 0; gently penalize extreme skew.
      final deviation = cosAngle.abs();
      scoreSum += (1.0 - math.max(0.0, deviation - 0.15) * 1.1).clamp(
        0.15,
        1.0,
      );
    }
    return (scoreSum / 4.0).clamp(0.0, 1.0);
  }

  static Uint8List _buildBinaryMask(
    Uint8List gray,
    int threshold, {
    required bool brightForeground,
  }) {
    final mask = Uint8List(gray.length);
    for (var i = 0; i < gray.length; i++) {
      mask[i] = (brightForeground ? gray[i] >= threshold : gray[i] <= threshold)
          ? 1
          : 0;
    }
    return mask;
  }
}
