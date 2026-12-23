import 'dart:math' as math;

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

/// Output/detection mode presets.
///
/// IMPORTANT: Paper-size presets ([a4], [a3], [a5], [letter], [legal]) only
/// influence optional output formatting after capture; they are NEVER used to
/// reject arbitrary rectangular documents during detection.
enum DetectionMode {
  autoDetect('Auto Detect'),
  freeFormat('Free Format'),
  a4('A4'),
  a3('A3'),
  a5('A5'),
  letter('Letter'),
  legal('Legal'),
  manualCrop('Manual Crop'),
  fullImage('Full Image');

  const DetectionMode(this.label);
  final String label;

  /// ISO / ANSI physical aspect ratio `(width / height)` in portrait orientation,
  /// or `null` when natural detected proportions should be preserved.
  double? get portraitAspectRatio => switch (this) {
    DetectionMode.a3 => 297.0 / 420.0,
    DetectionMode.a4 => 210.0 / 297.0,
    DetectionMode.a5 => 148.0 / 210.0,
    DetectionMode.letter => 8.5 / 11.0,
    DetectionMode.legal => 8.5 / 14.0,
    _ => null,
  };
}

/// Independently toggleable edge / segmentation strategies.
enum EdgeDetectionStrategy {
  otsuBright('otsu_paper'),
  otsuDark('dark_on_light_fallback'),
  sobelCanny('sobel_canny'),
  adaptiveThreshold('adaptive_shadow');

  const EdgeDetectionStrategy(this.id);
  final String id;
}

/// Configurable thresholds and strategy flags for universal document detection.
class DetectionConfig {
  const DetectionConfig({
    this.mode = DetectionMode.autoDetect,
    this.minAreaRatio = 0.045,
    this.maxAreaRatio = 0.96,
    this.minRectangularity = 0.48,
    this.minEdgeLengthNormalized = 0.06,
    this.minContrastGap = 20.0,
    this.minConfidence = 0.42,
    this.minEdgeSupport = 0.42,
    this.maxBorderTouchRatio = 0.58,
    this.liveLongEdge = 72,
    this.stillLongEdge = 160,
    this.enableIlluminationNormalization = true,
    this.enableMorphOpen = true,
    this.enableMorphClose = true,
    this.enableSubpixelRefinement = true,
    this.strategies = const <EdgeDetectionStrategy>{
      EdgeDetectionStrategy.otsuBright,
      EdgeDetectionStrategy.otsuDark,
      EdgeDetectionStrategy.sobelCanny,
      EdgeDetectionStrategy.adaptiveThreshold,
    },
  });

  /// Fast profile optimized for live camera frames on budget Android CPUs.
  const DetectionConfig.liveFast()
    : mode = DetectionMode.autoDetect,
      minAreaRatio = 0.055,
      maxAreaRatio = 0.94,
      minRectangularity = 0.50,
      minEdgeLengthNormalized = 0.07,
      minContrastGap = 22.0,
      minConfidence = 0.46,
      minEdgeSupport = 0.45,
      maxBorderTouchRatio = 0.52,
      liveLongEdge = 72,
      stillLongEdge = 160,
      enableIlluminationNormalization = true,
      enableMorphOpen = true,
      enableMorphClose = true,
      enableSubpixelRefinement = true,
      strategies = const <EdgeDetectionStrategy>{
        EdgeDetectionStrategy.otsuBright,
        EdgeDetectionStrategy.otsuDark,
        EdgeDetectionStrategy.adaptiveThreshold,
        EdgeDetectionStrategy.sobelCanny,
      };

  final DetectionMode mode;
  final double minAreaRatio;
  final double maxAreaRatio;
  final double minRectangularity;
  final double minEdgeLengthNormalized;
  final double minContrastGap;
  final double minConfidence;
  final double minEdgeSupport;
  final double maxBorderTouchRatio;
  final int liveLongEdge;
  final int stillLongEdge;
  final bool enableIlluminationNormalization;
  final bool enableMorphOpen;
  final bool enableMorphClose;
  final bool enableSubpixelRefinement;
  final Set<EdgeDetectionStrategy> strategies;

  DetectionConfig copyWith({
    DetectionMode? mode,
    double? minAreaRatio,
    double? maxAreaRatio,
    double? minRectangularity,
    double? minEdgeLengthNormalized,
    double? minContrastGap,
    double? minConfidence,
    double? minEdgeSupport,
    double? maxBorderTouchRatio,
    int? liveLongEdge,
    int? stillLongEdge,
    bool? enableIlluminationNormalization,
    bool? enableMorphOpen,
    bool? enableMorphClose,
    bool? enableSubpixelRefinement,
    Set<EdgeDetectionStrategy>? strategies,
  }) {
    return DetectionConfig(
      mode: mode ?? this.mode,
      minAreaRatio: minAreaRatio ?? this.minAreaRatio,
      maxAreaRatio: maxAreaRatio ?? this.maxAreaRatio,
      minRectangularity: minRectangularity ?? this.minRectangularity,
      minEdgeLengthNormalized:
          minEdgeLengthNormalized ?? this.minEdgeLengthNormalized,
      minContrastGap: minContrastGap ?? this.minContrastGap,
      minConfidence: minConfidence ?? this.minConfidence,
      minEdgeSupport: minEdgeSupport ?? this.minEdgeSupport,
      maxBorderTouchRatio: maxBorderTouchRatio ?? this.maxBorderTouchRatio,
      liveLongEdge: liveLongEdge ?? this.liveLongEdge,
      stillLongEdge: stillLongEdge ?? this.stillLongEdge,
      enableIlluminationNormalization:
          enableIlluminationNormalization ??
          this.enableIlluminationNormalization,
      enableMorphOpen: enableMorphOpen ?? this.enableMorphOpen,
      enableMorphClose: enableMorphClose ?? this.enableMorphClose,
      enableSubpixelRefinement:
          enableSubpixelRefinement ?? this.enableSubpixelRefinement,
      strategies: strategies ?? this.strategies,
    );
  }
}

/// Natural pixel dimensions computed directly from a detected quadrilateral.
class DocumentOutputDimensions {
  const DocumentOutputDimensions({
    required this.width,
    required this.height,
    required this.naturalAspectRatio,
    required this.isLandscape,
  });

  final int width;
  final int height;
  final double naturalAspectRatio;
  final bool isLandscape;

  /// Computes free-format output dimensions:
  /// `W = max(dist(TL, TR), dist(BL, BR))`
  /// `H = max(dist(TL, BL), dist(TR, BR))`
  ///
  /// When [targetMode] specifies a fixed paper preset (A3/A4/A5/Letter/Legal),
  /// fits within the natural pixel budget preserving orientation without
  /// clipping content. Otherwise preserves natural detected proportions.
  factory DocumentOutputDimensions.fromBoundary({
    required DocumentBoundary boundary,
    required int sourceWidth,
    required int sourceHeight,
    DetectionMode targetMode = DetectionMode.freeFormat,
    int minDimension = 32,
    int maxLongEdge = 4800,
  }) {
    final wScale = math.max(1, sourceWidth - 1).toDouble();
    final hScale = math.max(1, sourceHeight - 1).toDouble();

    double distPx(NormalizedPoint a, NormalizedPoint b) {
      final dx = (a.x - b.x) * wScale;
      final dy = (a.y - b.y) * hScale;
      return math.sqrt(dx * dx + dy * dy);
    }

    final widthTop = distPx(boundary.topLeft, boundary.topRight);
    final widthBottom = distPx(boundary.bottomLeft, boundary.bottomRight);
    final heightLeft = distPx(boundary.topLeft, boundary.bottomLeft);
    final heightRight = distPx(boundary.topRight, boundary.bottomRight);

    var rawW = math.max(widthTop, widthBottom);
    var rawH = math.max(heightLeft, heightRight);
    if (rawW < 1) rawW = 1;
    if (rawH < 1) rawH = 1;

    final isLandscape = rawW > rawH;
    final presetPortrait = targetMode.portraitAspectRatio;
    if (presetPortrait != null) {
      final targetAspect = isLandscape
          ? (1.0 / presetPortrait)
          : presetPortrait;
      final area = rawW * rawH;
      rawW = math.sqrt(area * targetAspect);
      rawH = area / math.max(1.0, rawW);
    }

    // Scale down proportionally if long edge exceeds [maxLongEdge] so aspect
    // ratio is NEVER distorted by independent axis clamping.
    final longEdge = math.max(rawW, rawH);
    if (longEdge > maxLongEdge) {
      final scale = maxLongEdge / longEdge;
      rawW *= scale;
      rawH *= scale;
    }

    final outW = math.max(minDimension, rawW.round());
    final outH = math.max(minDimension, rawH.round());
    return DocumentOutputDimensions(
      width: outW,
      height: outH,
      naturalAspectRatio: outW / outH,
      isLandscape: outW > outH,
    );
  }
}

/// Complete detection outcome including fallback guidance for manual crop.
class DetectionResult {
  const DetectionResult({
    required this.bestCandidate,
    required this.candidates,
    required this.latencyMs,
    required this.fallbackToManualCrop,
    required this.mode,
    this.reason,
  });

  final DocumentCandidate? bestCandidate;
  final List<DocumentCandidate> candidates;
  final double latencyMs;
  final bool fallbackToManualCrop;
  final DetectionMode mode;
  final String? reason;

  bool get hasReliableDetection =>
      bestCandidate != null && !fallbackToManualCrop;
}
