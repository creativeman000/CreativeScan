import 'dart:math' as math;

import 'package:creative_scan/features/scanner/detection/document_detector.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

/// Evaluates frame quality (sharpness, exposure, glare, size, corners, motion)
/// and returns one single prioritized user guidance message.
///
/// Quality assessment is strictly advisory — never block manual capture.
class CaptureQualityAnalyzer {
  const CaptureQualityAnalyzer({
    this.minSharpness = 16.0,
    this.minMeanLuma = 48.0,
    this.maxMeanLuma = 236.0,
    this.maxGlareRatio = 0.28,
    this.minAreaRatio = 0.08,
  });

  final double minSharpness;
  final double minMeanLuma;
  final double maxMeanLuma;
  final double maxGlareRatio;
  final double minAreaRatio;

  CaptureQualityReport analyze({
    required GrayscaleFrame frame,
    required DocumentBoundary? boundary,
    required bool isStable,
  }) {
    if (boundary == null || frame.pixels.isEmpty) {
      return const CaptureQualityReport(
        sharpness: 0,
        meanLuma: 0,
        glareRatio: 0,
        documentAreaRatio: 0,
        allCornersVisible: false,
        isSharpEnough: false,
        isExposureAcceptable: false,
        isGlareAcceptable: false,
        isSizeAcceptable: false,
        isStable: false,
        guidance: QualityGuidance.searching,
      );
    }

    final stats = _computeStats(frame);
    final sharpness = _computeLaplacianVariance(frame);
    final area = boundary.area;
    final cornersOk = boundary.allCornersVisible(margin: 0.015);
    final sizeOk = area >= minAreaRatio;
    final exposureOk =
        stats.meanLuma >= minMeanLuma && stats.meanLuma <= maxMeanLuma;
    final glareOk = stats.glareRatio <= maxGlareRatio;
    final sharpOk = sharpness >= minSharpness;

    final guidance = _pickGuidance(
      cornersOk: cornersOk,
      sizeOk: sizeOk,
      exposureOk: exposureOk,
      glareOk: glareOk,
      sharpOk: sharpOk,
      isStable: isStable,
    );

    return CaptureQualityReport(
      sharpness: sharpness,
      meanLuma: stats.meanLuma,
      glareRatio: stats.glareRatio,
      documentAreaRatio: area,
      allCornersVisible: cornersOk,
      isSharpEnough: sharpOk,
      isExposureAcceptable: exposureOk,
      isGlareAcceptable: glareOk,
      isSizeAcceptable: sizeOk,
      isStable: isStable,
      guidance: guidance,
    );
  }

  QualityGuidance _pickGuidance({
    required bool cornersOk,
    required bool sizeOk,
    required bool exposureOk,
    required bool glareOk,
    required bool sharpOk,
    required bool isStable,
  }) {
    if (!cornersOk) return QualityGuidance.keepCornersVisible;
    if (!sizeOk) return QualityGuidance.moveCloser;
    if (!exposureOk) return QualityGuidance.improveLighting;
    if (!glareOk) return QualityGuidance.reduceGlare;
    if (!sharpOk || !isStable) return QualityGuidance.holdSteady;
    return QualityGuidance.readyToScan;
  }

  _LumaStats _computeStats(GrayscaleFrame frame) {
    final len = frame.pixels.length;
    if (len == 0) return const _LumaStats(meanLuma: 0, glareRatio: 0);
    var sum = 0;
    var clipped = 0;
    for (var i = 0; i < len; i++) {
      final v = frame.pixels[i];
      sum += v;
      if (v >= 248) clipped++;
    }
    return _LumaStats(meanLuma: sum / len, glareRatio: clipped / len);
  }

  double _computeLaplacianVariance(GrayscaleFrame frame) {
    final w = frame.width;
    final h = frame.height;
    if (w < 4 || h < 4) return 0;

    var sum = 0.0;
    var count = 0;
    for (var y = 1; y < h - 1; y += 2) {
      for (var x = 1; x < w - 1; x += 2) {
        final idx = y * w + x;
        final c = frame.pixels[idx].toDouble();
        final lap =
            -4 * c +
            frame.pixels[idx - 1] +
            frame.pixels[idx + 1] +
            frame.pixels[idx - w] +
            frame.pixels[idx + w];
        sum += lap * lap;
        count++;
      }
    }
    return count == 0 ? 0 : math.sqrt(sum / count);
  }
}

class _LumaStats {
  const _LumaStats({required this.meanLuma, required this.glareRatio});
  final double meanLuma;
  final double glareRatio;
}
