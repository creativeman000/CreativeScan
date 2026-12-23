import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/camera/camera_coordinate_mapper.dart';
import 'package:creative_scan/features/scanner/capture/auto_capture_controller.dart';
import 'package:creative_scan/features/scanner/detection/document_detector.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';
import 'package:creative_scan/features/scanner/perspective/perspective_corrector.dart';
import 'package:creative_scan/features/scanner/quality/capture_quality_analyzer.dart';
import 'package:creative_scan/features/scanner/tracking/corner_tracker.dart';

GrayscaleFrame _makeRectFrame({
  required int w,
  required int h,
  required int bgLuma,
  required int fgLuma,
  required int x1,
  required int y1,
  required int x2,
  required int y2,
  bool withTextLines = false,
  bool skewed = false,
}) {
  final pixels = Uint8List(w * h)..fillRange(0, w * h, bgLuma);
  for (var y = y1; y <= y2; y++) {
    final progress = (y - y1) / max(1, y2 - y1);
    final shift = skewed ? ((1 - progress) * 4).round() : 0;
    final rowStart = (x1 + shift).clamp(0, w - 1);
    final rowEnd = (x2 - shift).clamp(0, w - 1);
    for (var x = rowStart; x <= rowEnd; x++) {
      pixels[y * w + x] = fgLuma;
    }
  }
  if (withTextLines) {
    for (var y = y1 + 5; y <= y2 - 5; y += 5) {
      for (var x = x1 + 6; x <= x2 - 6; x++) {
        pixels[y * w + x] = max(20, bgLuma + 15);
      }
    }
  }
  return GrayscaleFrame(pixels: pixels, width: w, height: h);
}

void main() {
  const detector = SmartDocumentDetector();
  const qualityAnalyzer = CaptureQualityAnalyzer();

  group('SmartDocumentDetector scenarios', () {
    test('detects straight document, notebook, receipt, and ID card', () {
      final straight = _makeRectFrame(
        w: 48,
        h: 64,
        bgLuma: 40,
        fgLuma: 225,
        x1: 7,
        y1: 9,
        x2: 40,
        y2: 54,
        withTextLines: true,
      );
      expect(detector.detectBest(straight), isNotNull);

      final receipt = _makeRectFrame(
        w: 48,
        h: 64,
        bgLuma: 45,
        fgLuma: 230,
        x1: 14,
        y1: 6,
        x2: 33,
        y2: 57,
        withTextLines: true,
      );
      expect(detector.detectBest(receipt), isNotNull);

      final idCard = _makeRectFrame(
        w: 48,
        h: 64,
        bgLuma: 38,
        fgLuma: 220,
        x1: 5,
        y1: 19,
        x2: 42,
        y2: 44,
      );
      expect(detector.detectBest(idCard), isNotNull);
    });

    test('detects perspective-distorted trapezoid and dark card fallback', () {
      final trapezoid = _makeRectFrame(
        w: 48,
        h: 64,
        bgLuma: 38,
        fgLuma: 230,
        x1: 6,
        y1: 10,
        x2: 41,
        y2: 52,
        skewed: true,
      );
      final bestTrap = detector.detectBest(trapezoid);
      expect(bestTrap, isNotNull);
      expect(bestTrap!.boundary.isConvexAndValid, isTrue);

      final darkOnLight = _makeRectFrame(
        w: 48,
        h: 64,
        bgLuma: 235,
        fgLuma: 48,
        x1: 8,
        y1: 14,
        x2: 39,
        y2: 48,
      );
      final bestFallback = detector.detectBest(darkOnLight);
      expect(bestFallback, isNotNull);
      expect(bestFallback!.strategy, 'dark_on_light_fallback');
    });

    test('rejects flat wall, no document, and random clutter', () {
      final flat = GrayscaleFrame(
        pixels: Uint8List(48 * 64)..fillRange(0, 48 * 64, 180),
        width: 48,
        height: 64,
      );
      expect(detector.detectBest(flat), isNull);

      final rng = Random(123);
      final clutter = GrayscaleFrame(
        pixels: Uint8List.fromList(
          List<int>.generate(48 * 64, (_) => rng.nextInt(256)),
        ),
        width: 48,
        height: 64,
      );
      expect(detector.detectBest(clutter), isNull);
    });

    test('selects best candidate when multiple rectangles exist', () {
      final pixels = Uint8List(48 * 64)..fillRange(0, 48 * 64, 35);
      // Small background rectangle
      for (var y = 4; y <= 14; y++) {
        for (var x = 4; x <= 14; x++) {
          pixels[y * 48 + x] = 210;
        }
      }
      // Large main document
      for (var y = 18; y <= 58; y++) {
        for (var x = 8; x <= 40; x++) {
          pixels[y * 48 + x] = 235;
        }
      }
      final best = detector.detectBest(
        GrayscaleFrame(pixels: pixels, width: 48, height: 64),
      );
      expect(best, isNotNull);
      expect(best!.boundary.topLeft.y, greaterThan(0.2));
    });

    test('measures live frame detection latency under 25ms on CPU', () {
      final frame = _makeRectFrame(
        w: 48,
        h: 64,
        bgLuma: 40,
        fgLuma: 225,
        x1: 7,
        y1: 9,
        x2: 40,
        y2: 54,
        withTextLines: true,
      );
      final sw = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        detector.detectBest(frame);
      }
      sw.stop();
      final avgMs = sw.elapsedMicroseconds / 1000.0 / 20.0;
      expect(avgMs, lessThan(25.0));
    });
  });

  group('DocumentBoundary & PerspectiveCorrector', () {
    test('orders arbitrary shuffled corners into TL, TR, BR, BL', () {
      final ordered = DocumentBoundary.orderCorners(const <NormalizedPoint>[
        NormalizedPoint(0.9, 0.9),
        NormalizedPoint(0.1, 0.9),
        NormalizedPoint(0.9, 0.1),
        NormalizedPoint(0.1, 0.1),
      ]);
      expect(ordered.topLeft.x, 0.1);
      expect(ordered.topLeft.y, 0.1);
      expect(ordered.topRight.x, 0.9);
      expect(ordered.bottomRight.y, 0.9);
      expect(ordered.bottomLeft.x, 0.1);
      expect(ordered.isConvexAndValid, isTrue);
    });

    test('rejects invalid self-intersecting bowtie polygons', () {
      const bowtie = DocumentBoundary(
        topLeft: NormalizedPoint(0.1, 0.1),
        topRight: NormalizedPoint(0.9, 0.9),
        bottomRight: NormalizedPoint(0.9, 0.1),
        bottomLeft: NormalizedPoint(0.1, 0.9),
      );
      expect(bowtie.isConvexAndValid, isFalse);
    });

    test('flattens a skewed white quad cleanly via homography', () {
      final src = img.Image(width: 200, height: 240);
      img.fill(src, color: img.ColorRgb8(20, 20, 20));
      for (var y = 40; y < 200; y++) {
        final t = (y - 40) / 160.0;
        final left = (30 + (1 - t) * 20).round();
        final right = (170 - (1 - t) * 20).round();
        for (var x = left; x < right; x++) {
          src.setPixelRgb(x, y, 240, 240, 240);
        }
      }
      const quad = DocumentBoundary(
        topLeft: NormalizedPoint(50 / 199, 40 / 239),
        topRight: NormalizedPoint(150 / 199, 40 / 239),
        bottomRight: NormalizedPoint(170 / 199, 200 / 239),
        bottomLeft: NormalizedPoint(30 / 199, 200 / 239),
      );
      final warped = PerspectiveCorrector.warpImage(src, quad);
      expect(warped.width, greaterThan(100));
      expect(warped.height, greaterThan(120));
      // Center of flattened output should be bright white paper.
      expect(
        warped.getPixel(warped.width ~/ 2, warped.height ~/ 2).r,
        greaterThan(220),
      );
    });
  });

  group('CameraCoordinateMapper', () {
    test('maps preview points with BoxFit.cover and mirroring', () {
      final pts = CameraCoordinateMapper.mapBoundaryToViewport(
        boundary: DocumentBoundary.fullFrame,
        previewSizePortrait: const Size(360, 640),
        viewportSize: const Size(360, 640),
        mirrorHorizontal: true,
      );
      expect(pts.first.dx, closeTo(0.95 * 360, 1.0));
      expect(pts.first.dy, closeTo(0.05 * 640, 1.0));
    });
  });

  group('CornerTracker, Quality & AutoCaptureController', () {
    test('requires stability window and prevents duplicate captures', () {
      final frame = _makeRectFrame(
        w: 48,
        h: 64,
        bgLuma: 40,
        fgLuma: 225,
        x1: 7,
        y1: 9,
        x2: 40,
        y2: 54,
        withTextLines: true,
      );
      final sig = SmartDocumentDetector.computeSceneSignature(frame);
      final tracker = CornerTracker();
      final candidate = detector.detectBest(frame);
      final tracked = tracker.update(candidate);
      final quality = qualityAnalyzer.analyze(
        frame: frame,
        boundary: tracked,
        isStable: true,
      );
      expect(quality.isReadyForAutoCapture, isTrue);

      final fsm = AutoCaptureController(
        stabilityWindow: const Duration(milliseconds: 900),
        cooldownDuration: const Duration(milliseconds: 1000),
      );
      final t0 = DateTime.utc(2026, 12, 20, 12, 0, 0);

      expect(
        fsm.evaluate(
          boundary: tracked,
          quality: quality,
          sceneSignature: sig,
          now: t0,
          autoCaptureEnabled: true,
        ),
        isFalse,
      );
      expect(fsm.state, AutoCaptureState.stabilizing);

      expect(
        fsm.evaluate(
          boundary: tracked,
          quality: quality,
          sceneSignature: sig,
          now: t0.add(const Duration(milliseconds: 950)),
          autoCaptureEnabled: true,
        ),
        isTrue,
      );

      fsm.markCapturing(sceneSignature: sig);
      fsm.markCompleted(t0.add(const Duration(milliseconds: 1000)));

      // Same page after cooldown must NOT duplicate-capture!
      expect(
        fsm.evaluate(
          boundary: tracked,
          quality: quality,
          sceneSignature: sig,
          now: t0.add(const Duration(seconds: 5)),
          autoCaptureEnabled: true,
        ),
        isFalse,
      );
      expect(fsm.isAwaitingSceneChange, isTrue);
    });
  });
}
