import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/detection/document_detector.dart';
import 'package:creative_scan/features/scanner/domain/detection_config.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';
import 'package:creative_scan/features/scanner/perspective/perspective_corrector.dart';

/// Real-time detection result from a camera frame or still image.
class LiveEdgeResult {
  const LiveEdgeResult({
    required this.quad,
    required this.confidence,
    required this.isDocumentLikely,
  });

  static const LiveEdgeResult none = LiveEdgeResult(
    quad: DocumentQuad.fullFrame,
    confidence: 0,
    isDocumentLikely: false,
  );

  final DocumentQuad quad;
  final double confidence;
  final bool isDocumentLikely;
}

/// Pure-Dart on-device document image processor backed by `package:image`.
///
/// Uses Otsu adaptive luminance thresholding + largest connected-component
/// analysis + rectangularity, border-touch, aspect-ratio, and perimeter
/// contrast checks to detect actual sheets of paper and reject walls, hands,
/// blankets, and random clutter.
class ImageProcessingService {
  const ImageProcessingService();

  /// Computes maximum normalized movement across all 4 corners between two quads.
  static double quadMaxCornerDelta(DocumentQuad a, DocumentQuad b) {
    double dist(NormalizedPoint p1, NormalizedPoint p2) {
      final dx = p1.x - p2.x;
      final dy = p1.y - p2.y;
      return math.sqrt(dx * dx + dy * dy);
    }

    return math.max(
      math.max(dist(a.topLeft, b.topLeft), dist(a.topRight, b.topRight)),
      math.max(
        dist(a.bottomRight, b.bottomRight),
        dist(a.bottomLeft, b.bottomLeft),
      ),
    );
  }

  /// Fast real-time universal document detector on CameraX Y-plane luminance bytes.
  ///
  /// Delegates to [SmartDocumentDetector] so live preview and still capture share
  /// the exact same free-format multi-strategy engine (no duplicate cutoff logic).
  static LiveEdgeResult detectQuadFromLumaPlane({
    required Uint8List yBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    int sensorRotation = 90,
  }) {
    if (width < 48 || height < 48 || yBytes.isEmpty) {
      return LiveEdgeResult.none;
    }

    final frame = SmartDocumentDetector.fromLumaPlane(
      yBytes: yBytes,
      width: width,
      height: height,
      bytesPerRow: bytesPerRow,
      sensorRotation: sensorRotation,
    );
    final candidate = const SmartDocumentDetector(
      config: DetectionConfig.liveFast(),
    ).detectBest(frame);
    if (candidate == null) return LiveEdgeResult.none;
    return LiveEdgeResult(
      quad: candidate.boundary.toQuad(),
      confidence: candidate.score,
      isDocumentLikely: true,
    );
  }

  /// Detects a rectangular document of arbitrary proportions inside `[gw x gh]`.
  /// Delegates to [SmartDocumentDetector] (V4 P1 universal free-format engine).
  static LiveEdgeResult detectPaperQuadInGrayGrid(
    Uint8List grid,
    int gw,
    int gh,
  ) {
    final total = gw * gh;
    if (total < 64 || grid.length < total) return LiveEdgeResult.none;
    final candidate = const SmartDocumentDetector().detectBest(
      GrayscaleFrame(pixels: grid, width: gw, height: gh),
    );
    if (candidate == null) return LiveEdgeResult.none;
    return LiveEdgeResult(
      quad: candidate.boundary.toQuad(),
      confidence: candidate.score,
      isDocumentLikely: true,
    );
  }

  /// Detects a document 4-corner quad on a still JPEG/PNG photo using the
  /// universal multi-strategy [SmartDocumentDetector] inside a background isolate.
  Future<DocumentQuad> detectDocumentQuad(Uint8List imageBytes) {
    return Isolate.run(() => _detectQuadSync(imageBytes));
  }

  /// Detects full structured [DetectionResult] (confidence + fallback flag).
  Future<DetectionResult> detectDocument(
    Uint8List imageBytes, {
    DetectionConfig config = const DetectionConfig(),
  }) {
    return Isolate.run(() => _detectSync(imageBytes, config));
  }

  Future<Uint8List> processDocumentPage({
    required Uint8List sourceBytes,
    required EnhancementOptions options,
    int rotationDegrees = 0,
    bool flipHorizontal = false,
    DocumentQuad? cropQuad,
    String? annotationText,
    int jpegQuality = 88,
    DetectionMode outputMode = DetectionMode.freeFormat,
  }) {
    return Isolate.run(
      () => _processSync(
        sourceBytes: sourceBytes,
        options: options,
        rotationDegrees: rotationDegrees,
        flipHorizontal: flipHorizontal,
        cropQuad: cropQuad,
        annotationText: annotationText,
        jpegQuality: jpegQuality,
        outputMode: outputMode,
      ),
    );
  }

  Future<double> estimateSharpnessScore(Uint8List imageBytes) {
    return Isolate.run(() => _estimateSharpnessSync(imageBytes));
  }

  Future<Uint8List> createThumbnail(
    Uint8List sourceBytes, {
    int maxSide = 320,
  }) {
    return Isolate.run(() {
      final decoded = img.decodeImage(sourceBytes);
      if (decoded == null) return sourceBytes;
      final resized = decoded.width >= decoded.height
          ? img.copyResize(decoded, width: math.min(maxSide, decoded.width))
          : img.copyResize(decoded, height: math.min(maxSide, decoded.height));
      return Uint8List.fromList(img.encodeJpg(resized, quality: 78));
    });
  }

  static DetectionResult _detectSync(
    Uint8List imageBytes,
    DetectionConfig config,
  ) {
    final frame = SmartDocumentDetector.fromImageBytes(
      imageBytes,
      maxLongEdge: config.stillLongEdge,
    );
    return SmartDocumentDetector(config: config).detect(frame);
  }

  static DocumentQuad _detectQuadSync(Uint8List imageBytes) {
    final result = _detectSync(imageBytes, const DetectionConfig());
    return result.bestCandidate?.boundary.toQuad() ?? DocumentQuad.fullFrame;
  }

  static double _estimateSharpnessSync(Uint8List imageBytes) {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) return 0;
    final small = img.copyResize(decoded, width: math.min(240, decoded.width));
    final gray = img.grayscale(small);

    var sum = 0.0;
    var count = 0;
    for (var y = 1; y < gray.height - 1; y++) {
      for (var x = 1; x < gray.width - 1; x++) {
        final c = gray.getPixel(x, y).r.toDouble();
        final lap =
            -4 * c +
            gray.getPixel(x - 1, y).r +
            gray.getPixel(x + 1, y).r +
            gray.getPixel(x, y - 1).r +
            gray.getPixel(x, y + 1).r;
        sum += lap * lap;
        count++;
      }
    }
    return count == 0 ? 0 : sum / count;
  }

  static Uint8List _processSync({
    required Uint8List sourceBytes,
    required EnhancementOptions options,
    required int rotationDegrees,
    required bool flipHorizontal,
    required DocumentQuad? cropQuad,
    required String? annotationText,
    required int jpegQuality,
    required DetectionMode outputMode,
  }) {
    final raw = img.decodeImage(sourceBytes);
    if (raw == null) return sourceBytes;
    var working = img.bakeOrientation(raw);

    final normalizedRot = ((rotationDegrees % 360) + 360) % 360;
    if (normalizedRot != 0) {
      working = img.copyRotate(working, angle: normalizedRot);
    }
    if (flipHorizontal) {
      working = img.flipHorizontal(working);
    }

    if (cropQuad != null) {
      // True 4-point perspective correction (free-format or optional preset).
      working = PerspectiveCorrector.warpImage(
        working,
        DocumentBoundary.fromQuad(cropQuad),
        options: PerspectiveOptions(targetMode: outputMode),
      );
    }

    switch (options.filter) {
      case EnhancementFilter.original:
        break;
      case EnhancementFilter.autoEnhance:
        working = img.adjustColor(working, contrast: 1.18, brightness: 1.05);
      case EnhancementFilter.magicColor:
        working = img.adjustColor(
          working,
          contrast: 1.32,
          brightness: 1.08,
          saturation: 1.25,
        );
      case EnhancementFilter.grayscale:
        working = img.grayscale(working);
      case EnhancementFilter.highContrast:
        working = img.grayscale(working);
        working = img.adjustColor(working, contrast: 1.65, brightness: 1.06);
      case EnhancementFilter.blackAndWhite:
        working = img.grayscale(working);
        working = _applyThreshold(working, 148);
      case EnhancementFilter.document:
        working = img.adjustColor(
          working,
          contrast: 1.35,
          brightness: 1.14,
          saturation: 0.72,
        );
      case EnhancementFilter.whiteboard:
        working = img.adjustColor(
          working,
          contrast: 1.45,
          brightness: 1.2,
          saturation: 1.1,
        );
    }

    if (options.noiseReduction) {
      working = img.gaussianBlur(working, radius: 1);
    }
    if (options.shadowReduction || options.backgroundWhitening) {
      working = img.adjustColor(
        working,
        brightness: options.backgroundWhitening ? 1.12 : 1.06,
        contrast: options.shadowReduction ? 1.18 : 1.08,
      );
    }

    final hasManual =
        options.brightness != 0 ||
        options.contrast != 0 ||
        options.saturation != 0 ||
        options.exposure != 0;
    if (hasManual) {
      working = img.adjustColor(
        working,
        brightness: (1.0 + options.brightness * 0.4 + options.exposure * 0.3)
            .clamp(0.4, 2.0),
        contrast: (1.0 + options.contrast * 0.6).clamp(0.4, 2.2),
        saturation: (1.0 + options.saturation * 0.8).clamp(0.0, 2.2),
      );
    }

    final note = annotationText?.trim();
    if (note != null && note.isNotEmpty) {
      final barHeight = math.max(44, (working.height * 0.055).round());
      img.fillRect(
        working,
        x1: 0,
        y1: working.height - barHeight,
        x2: working.width,
        y2: working.height,
        color: img.ColorRgba8(14, 18, 59, 210),
      );
      img.drawString(
        working,
        note,
        font: img.arial24,
        x: 18,
        y: working.height - barHeight + math.max(6, (barHeight - 24) ~/ 2),
        color: img.ColorRgb8(255, 255, 255),
      );
    }

    return Uint8List.fromList(
      img.encodeJpg(working, quality: jpegQuality.clamp(40, 100)),
    );
  }

  static img.Image _applyThreshold(img.Image gray, int threshold) {
    for (final pixel in gray) {
      final v = pixel.r >= threshold ? 255 : 0;
      pixel
        ..r = v
        ..g = v
        ..b = v;
    }
    return gray;
  }
}
