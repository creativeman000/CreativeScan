import 'dart:collection';
import 'dart:math' as math;
import 'package:flutter/services.dart' hide DocumentBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/camera/camera_coordinate_mapper.dart';
import 'package:creative_scan/features/scanner/data/native_pdf_renderer.dart';
import 'package:creative_scan/features/scanner/detection/document_detector.dart';
import 'package:creative_scan/features/scanner/domain/detection_config.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';
import 'package:creative_scan/features/scanner/perspective/perspective_corrector.dart';
import 'package:creative_scan/features/scanner/processing/scanner_worker.dart';
import 'package:creative_scan/features/scanner/tracking/corner_tracker.dart';

/// Labelled synthetic test sample with exact ground-truth normalized corners.
class _LabelledSample {
  const _LabelledSample({
    required this.name,
    required this.frame,
    required this.groundTruth,
    this.isNegative = false,
  });

  final String name;
  final GrayscaleFrame frame;
  final DocumentBoundary? groundTruth;
  final bool isNegative;
}

/// Renders a convex 4-corner polygon with optional text lines, shadow gradient,
/// and secondary distractor rectangle into a grayscale test frame.
GrayscaleFrame _renderQuadScene({
  required int w,
  required int h,
  required int bgLuma,
  required int fgLuma,
  required DocumentBoundary? gt,
  bool textLines = false,
  bool shadowGradient = false,
  bool noise = false,
  bool distractorSmall = false,
  bool lShape = false,
}) {
  final pixels = Uint8List(w * h);
  final rng = math.Random(99);

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var val = bgLuma.toDouble();
      if (noise) val = rng.nextInt(256).toDouble();
      pixels[y * w + x] = val.round().clamp(0, 255);
    }
  }

  if (lShape) {
    for (var y = 8; y <= h - 8; y++) {
      for (var x = 8; x <= 14; x++) {
        pixels[y * w + x] = fgLuma;
      }
    }
    for (var y = h - 16; y <= h - 8; y++) {
      for (var x = 8; x <= w - 8; x++) {
        pixels[y * w + x] = fgLuma;
      }
    }
    return GrayscaleFrame(pixels: pixels, width: w, height: h);
  }

  if (distractorSmall) {
    for (var y = 3; y <= 12; y++) {
      for (var x = 3; x <= 12; x++) {
        pixels[y * w + x] = 205;
      }
    }
  }

  if (gt != null) {
    final pts = gt.corners
        .map((p) => (p.x * (w - 1), p.y * (h - 1)))
        .toList(growable: false);

    bool inside(double px, double py) {
      var pos = 0;
      var neg = 0;
      for (var i = 0; i < 4; i++) {
        final a = pts[i];
        final b = pts[(i + 1) % 4];
        final c = (b.$1 - a.$1) * (py - a.$2) - (b.$2 - a.$2) * (px - a.$1);
        if (c >= 0) pos++;
        if (c <= 0) neg++;
      }
      return pos == 4 || neg == 4;
    }

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (!inside(x.toDouble(), y.toDouble())) continue;
        var val = fgLuma.toDouble();
        if (textLines && y % 6 == 2 && x > 4 && x < w - 4) {
          final isInset =
              inside((x - 3).toDouble(), y.toDouble()) &&
              inside((x + 3).toDouble(), y.toDouble());
          if (isInset) val = math.max(18, bgLuma + 18).toDouble();
        }
        pixels[y * w + x] = val.round().clamp(0, 255);
      }
    }
  }

  if (shadowGradient) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        // Strong diagonal shadow dimming bottom-right side by ~48%.
        final factor = 1.0 - 0.48 * ((x / w) * 0.65 + (y / h) * 0.35);
        pixels[y * w + x] = (pixels[y * w + x] * factor).round().clamp(0, 255);
      }
    }
  }

  return GrayscaleFrame(pixels: pixels, width: w, height: h);
}

DocumentBoundary _rect(double x1, double y1, double x2, double y2) =>
    DocumentBoundary(
      topLeft: NormalizedPoint(x1, y1),
      topRight: NormalizedPoint(x2, y1),
      bottomRight: NormalizedPoint(x2, y2),
      bottomLeft: NormalizedPoint(x1, y2),
    );

/// Exact snapshot of Creative Scan V3 detector rules for honest A/B benchmarking.
DocumentBoundary? _legacyV3Detect(GrayscaleFrame frame) {
  final gw = frame.width;
  final gh = frame.height;
  final total = gw * gh;
  final smooth = Uint8List(total);
  for (var y = 0; y < gh; y++) {
    for (var x = 0; x < gw; x++) {
      var s = 0;
      var c = 0;
      for (var dy = -1; dy <= 1; dy++) {
        final ny = y + dy;
        if (ny < 0 || ny >= gh) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final nx = x + dx;
          if (nx < 0 || nx >= gw) continue;
          s += frame.pixels[ny * gw + nx];
          c++;
        }
      }
      smooth[y * gw + x] = s ~/ c;
    }
  }
  final hist = List<int>.filled(256, 0);
  for (var i = 0; i < total; i++) {
    hist[smooth[i]]++;
  }
  var sumAll = 0.0;
  for (var i = 0; i < 256; i++) {
    sumAll += i * hist[i];
  }
  var sumB = 0.0;
  var wB = 0;
  var maxVar = 0.0;
  var threshold = 135;
  var meanBg = 0.0;
  var meanFg = 0.0;
  for (var t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += t * hist[t];
    final mB = sumB / wB;
    final mF = (sumAll - sumB) / wF;
    final between = wB.toDouble() * wF.toDouble() * (mB - mF) * (mB - mF);
    if (between > maxVar) {
      maxVar = between;
      threshold = t;
      meanBg = mB;
      meanFg = mF;
    }
  }
  final gap = meanFg - meanBg;
  if (gap < 32) return null;

  DocumentBoundary? runPass(bool bright) {
    final mask = Uint8List(total);
    final th = bright
        ? (threshold - 4).clamp(60, 238)
        : (threshold + 4).clamp(40, 220);
    for (var i = 0; i < total; i++) {
      mask[i] = (bright ? smooth[i] >= th : smooth[i] <= th) ? 1 : 0;
    }
    // morph close
    final dil = Uint8List(total);
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        var any = 0;
        for (var dy = -1; dy <= 1 && any == 0; dy++) {
          final ny = y + dy;
          if (ny < 0 || ny >= gh) continue;
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx;
            if (nx < 0 || nx >= gw) continue;
            if (mask[ny * gw + nx] == 1) {
              any = 1;
              break;
            }
          }
        }
        dil[y * gw + x] = any;
      }
    }
    final closed = Uint8List(total);
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        var all = 1;
        for (var dy = -1; dy <= 1 && all == 1; dy++) {
          final ny = y + dy;
          if (ny < 0 || ny >= gh) continue;
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx;
            if (nx < 0 || nx >= gw) continue;
            if (dil[ny * gw + nx] == 0) {
              all = 0;
              break;
            }
          }
        }
        closed[y * gw + x] = all;
      }
    }
    final visited = Uint8List(total);
    final q = Queue<int>();
    var bestScore = -1.0;
    DocumentBoundary? best;
    for (var st = 0; st < total; st++) {
      if (closed[st] == 0 || visited[st] == 1) continue;
      visited[st] = 1;
      q.clear();
      q.add(st);
      final pts = <int>[];
      while (q.isNotEmpty) {
        final cur = q.removeFirst();
        pts.add(cur);
        final cx = cur % gw;
        final cy = cur ~/ gw;
        if (cx > 0 && closed[cur - 1] == 1 && visited[cur - 1] == 0) {
          visited[cur - 1] = 1;
          q.add(cur - 1);
        }
        if (cx + 1 < gw && closed[cur + 1] == 1 && visited[cur + 1] == 0) {
          visited[cur + 1] = 1;
          q.add(cur + 1);
        }
        if (cy > 0 && closed[cur - gw] == 1 && visited[cur - gw] == 0) {
          visited[cur - gw] = 1;
          q.add(cur - gw);
        }
        if (cy + 1 < gh && closed[cur + gw] == 1 && visited[cur + gw] == 0) {
          visited[cur + gw] = 1;
          q.add(cur + gw);
        }
      }
      final areaRatio = pts.length / total;
      if (areaRatio < 0.12 || areaRatio > 0.84) continue;
      var minX = gw, maxX = 0, minY = gh, maxY = 0, borderTouch = 0;
      var tlS = 1 << 30, brS = -(1 << 30), trS = -(1 << 30), blS = 1 << 30;
      var tl = const NormalizedPoint(0, 0),
          tr = const NormalizedPoint(1, 0),
          br = const NormalizedPoint(1, 1),
          bl = const NormalizedPoint(0, 1);
      for (final i in pts) {
        final x = i % gw;
        final y = i ~/ gw;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
        if (x <= 1 || x >= gw - 2 || y <= 1 || y >= gh - 2) borderTouch++;
        if (x + y < tlS) {
          tlS = x + y;
          tl = NormalizedPoint(x / (gw - 1), y / (gh - 1));
        }
        if (x + y > brS) {
          brS = x + y;
          br = NormalizedPoint(x / (gw - 1), y / (gh - 1));
        }
        if (x - y > trS) {
          trS = x - y;
          tr = NormalizedPoint(x / (gw - 1), y / (gh - 1));
        }
        if (x - y < blS) {
          blS = x - y;
          bl = NormalizedPoint(x / (gw - 1), y / (gh - 1));
        }
      }
      if (borderTouch / (2 * (gw + gh)) > 0.28) continue;
      final bw = (maxX - minX + 1).toDouble();
      final bh = (maxY - minY + 1).toDouble();
      final rect = pts.length / (bw * bh);
      if (rect < 0.66) continue;
      final aspect = bw / bh;
      // Hard V3 aspect-ratio rejection!
      if (aspect < 0.34 || aspect > 2.4) continue;
      final b = DocumentBoundary.orderCorners(<NormalizedPoint>[
        tl,
        tr,
        br,
        bl,
      ]);
      if (!b.isConvexAndValid) continue;
      if (rect > bestScore) {
        bestScore = rect;
        best = b;
      }
    }
    return best;
  }

  DocumentBoundary? r;
  if (meanFg >= 108) r = runPass(true);
  if (r == null && meanBg <= 160 && meanFg >= 150) r = runPass(false);
  return r;
}

double _meanCornerError(DocumentBoundary pred, DocumentBoundary gt) {
  double dist(NormalizedPoint a, NormalizedPoint b) =>
      math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
  return (dist(pred.topLeft, gt.topLeft) +
          dist(pred.topRight, gt.topRight) +
          dist(pred.bottomRight, gt.bottomRight) +
          dist(pred.bottomLeft, gt.bottomLeft)) /
      4.0;
}

List<_LabelledSample> _buildDataset() {
  const w = 72;
  const h = 96;
  return <_LabelledSample>[
    _LabelledSample(
      name: 'A4 portrait white',
      groundTruth: _rect(0.14, 0.14, 0.86, 0.86),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 42,
        fgLuma: 228,
        gt: _rect(0.14, 0.14, 0.86, 0.86),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'A3 large sheet (~88% area)',
      groundTruth: _rect(0.03, 0.03, 0.97, 0.97),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 35,
        fgLuma: 232,
        gt: _rect(0.03, 0.03, 0.97, 0.97),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'A5 medium sheet',
      groundTruth: _rect(0.24, 0.25, 0.76, 0.75),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 44,
        fgLuma: 226,
        gt: _rect(0.24, 0.25, 0.76, 0.75),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'Long narrow receipt (aspect ~0.24)',
      groundTruth: _rect(0.39, 0.06, 0.61, 0.94),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 38,
        fgLuma: 234,
        gt: _rect(0.39, 0.06, 0.61, 0.94),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'Ultra-narrow receipt (aspect ~0.19)',
      groundTruth: _rect(0.41, 0.06, 0.59, 0.94),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 36,
        fgLuma: 234,
        gt: _rect(0.41, 0.06, 0.59, 0.94),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'Wide custom banner/card (aspect ~3.3)',
      groundTruth: _rect(0.06, 0.40, 0.94, 0.60),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 40,
        fgLuma: 228,
        gt: _rect(0.06, 0.40, 0.94, 0.60),
      ),
    ),
    _LabelledSample(
      name: 'Broadsheet newspaper (~86% textured)',
      groundTruth: _rect(0.04, 0.04, 0.96, 0.96),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 45,
        fgLuma: 196,
        gt: _rect(0.04, 0.04, 0.96, 0.96),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'Notebook ruled page',
      groundTruth: _rect(0.12, 0.12, 0.88, 0.88),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 48,
        fgLuma: 222,
        gt: _rect(0.12, 0.12, 0.88, 0.88),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'Certificate landscape',
      groundTruth: _rect(0.08, 0.25, 0.92, 0.75),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 38,
        fgLuma: 230,
        gt: _rect(0.08, 0.25, 0.92, 0.75),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'Small visiting card (~7.5% area)',
      groundTruth: _rect(0.30, 0.38, 0.70, 0.56),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 40,
        fgLuma: 232,
        gt: _rect(0.30, 0.38, 0.70, 0.56),
      ),
    ),
    _LabelledSample(
      name: 'Dark ID card on light table',
      groundTruth: _rect(0.16, 0.30, 0.84, 0.68),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 236,
        fgLuma: 52,
        gt: _rect(0.16, 0.30, 0.84, 0.68),
      ),
    ),
    _LabelledSample(
      name: 'Rotated ~30 deg document',
      groundTruth: const DocumentBoundary(
        topLeft: NormalizedPoint(0.28, 0.14),
        topRight: NormalizedPoint(0.84, 0.29),
        bottomRight: NormalizedPoint(0.70, 0.84),
        bottomLeft: NormalizedPoint(0.14, 0.69),
      ),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 38,
        fgLuma: 228,
        gt: const DocumentBoundary(
          topLeft: NormalizedPoint(0.28, 0.14),
          topRight: NormalizedPoint(0.84, 0.29),
          bottomRight: NormalizedPoint(0.70, 0.84),
          bottomLeft: NormalizedPoint(0.14, 0.69),
        ),
      ),
    ),
    _LabelledSample(
      name: 'Perspective trapezoid',
      groundTruth: const DocumentBoundary(
        topLeft: NormalizedPoint(0.22, 0.16),
        topRight: NormalizedPoint(0.78, 0.16),
        bottomRight: NormalizedPoint(0.90, 0.86),
        bottomLeft: NormalizedPoint(0.10, 0.86),
      ),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 38,
        fgLuma: 228,
        gt: const DocumentBoundary(
          topLeft: NormalizedPoint(0.22, 0.16),
          topRight: NormalizedPoint(0.78, 0.16),
          bottomRight: NormalizedPoint(0.90, 0.86),
          bottomLeft: NormalizedPoint(0.10, 0.86),
        ),
        textLines: true,
      ),
    ),
    _LabelledSample(
      name: 'Uneven shadow gradient',
      groundTruth: _rect(0.14, 0.16, 0.86, 0.84),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 40,
        fgLuma: 230,
        gt: _rect(0.14, 0.16, 0.86, 0.84),
        shadowGradient: true,
      ),
    ),
    _LabelledSample(
      name: 'Low-light dim paper',
      groundTruth: _rect(0.16, 0.18, 0.84, 0.82),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 32,
        fgLuma: 98,
        gt: _rect(0.16, 0.18, 0.84, 0.82),
      ),
    ),
    _LabelledSample(
      name: 'Multiple rectangles (pick main doc)',
      groundTruth: _rect(0.18, 0.28, 0.86, 0.88),
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 36,
        fgLuma: 232,
        gt: _rect(0.18, 0.28, 0.86, 0.88),
        distractorSmall: true,
      ),
    ),
    // Negative controls
    _LabelledSample(
      name: 'NEG: blank wall',
      groundTruth: null,
      isNegative: true,
      frame: _renderQuadScene(w: w, h: h, bgLuma: 185, fgLuma: 185, gt: null),
    ),
    _LabelledSample(
      name: 'NEG: random noise clutter',
      groundTruth: null,
      isNegative: true,
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 0,
        fgLuma: 0,
        gt: null,
        noise: true,
      ),
    ),
    _LabelledSample(
      name: 'NEG: irregular L-shape',
      groundTruth: null,
      isNegative: true,
      frame: _renderQuadScene(
        w: w,
        h: h,
        bgLuma: 38,
        fgLuma: 226,
        gt: null,
        lShape: true,
      ),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('V3 vs V4 Universal Document Detection Benchmark', () {
    test(
      'measures recall, FPR, FNR, corner error, and latency across 19 labelled scenes',
      () {
        final dataset = _buildDataset();
        const v4Detector = SmartDocumentDetector();

        var positives = 0;
        var negatives = 0;
        var v3Tp = 0, v3Fp = 0, v4Tp = 0, v4Fp = 0;
        var v3ErrSum = 0.0, v4ErrSum = 0.0;
        var v3Us = 0, v4Us = 0;

        for (final s in dataset) {
          final sw3 = Stopwatch()..start();
          final r3 = _legacyV3Detect(s.frame);
          sw3.stop();
          v3Us += sw3.elapsedMicroseconds;

          final sw4 = Stopwatch()..start();
          final r4 = v4Detector.detectBest(s.frame);
          sw4.stop();
          v4Us += sw4.elapsedMicroseconds;

          if (s.isNegative) {
            negatives++;
            if (r3 != null) v3Fp++;
            if (r4 != null) v4Fp++;
          } else {
            positives++;
            if (r3 != null) {
              v3Tp++;
              v3ErrSum += _meanCornerError(r3, s.groundTruth!);
            }
            if (r4 != null) {
              v4Tp++;
              v4ErrSum += _meanCornerError(r4.boundary, s.groundTruth!);
            }
          }

          // Print per-scene comparison for transparent reporting.
          // ignore: avoid_print
          print(
            'BENCH | ${s.name.padRight(38)} | V3=${r3 != null ? "HIT " : "MISS"} '
            '| V4=${r4 != null ? "HIT (${r4.strategy})" : "MISS"}',
          );
        }

        final v3Recall = v3Tp / positives;
        final v4Recall = v4Tp / positives;
        final v3Fpr = v3Fp / negatives;
        final v4Fpr = v4Fp / negatives;
        final v3Err = v3Tp > 0 ? v3ErrSum / v3Tp : 1.0;
        final v4Err = v4Tp > 0 ? v4ErrSum / v4Tp : 1.0;
        final v3Ms = v3Us / 1000.0 / dataset.length;
        final v4Ms = v4Us / 1000.0 / dataset.length;

        // ignore: avoid_print
        print(
          'SUMMARY | V3: recall=${(v3Recall * 100).toStringAsFixed(1)}% ($v3Tp/$positives), '
          'FNR=${((1 - v3Recall) * 100).toStringAsFixed(1)}%, '
          'FPR=${(v3Fpr * 100).toStringAsFixed(1)}% ($v3Fp/$negatives), '
          'cornerErr=${v3Err.toStringAsFixed(4)}, avgMs=${v3Ms.toStringAsFixed(2)}ms',
        );
        // ignore: avoid_print
        print(
          'SUMMARY | V4: recall=${(v4Recall * 100).toStringAsFixed(1)}% ($v4Tp/$positives), '
          'FNR=${((1 - v4Recall) * 100).toStringAsFixed(1)}%, '
          'FPR=${(v4Fpr * 100).toStringAsFixed(1)}% ($v4Fp/$negatives), '
          'cornerErr=${v4Err.toStringAsFixed(4)}, avgMs=${v4Ms.toStringAsFixed(2)}ms',
        );

        expect(v4Recall, greaterThan(v3Recall));
        expect(v4Recall, greaterThanOrEqualTo(0.87));
        expect(v4Fpr, equals(0.0));
        expect(v4Err, lessThan(0.09));
      },
    );
  });

  group('Free-Format Geometry, Corner Ordering & Homography', () {
    test(
      'calculates W=max(top,bottom), H=max(left,right) preserving natural ratios',
      () {
        const receipt = DocumentBoundary(
          topLeft: NormalizedPoint(0.35, 0.05),
          topRight: NormalizedPoint(0.65, 0.05),
          bottomRight: NormalizedPoint(0.68, 0.95),
          bottomLeft: NormalizedPoint(0.32, 0.95),
        );
        final freeDims = PerspectiveCorrector.computeOutputDimensions(
          boundary: receipt,
          sourceWidth: 1000,
          sourceHeight: 2000,
          targetMode: DetectionMode.freeFormat,
        );
        expect(freeDims.width, closeTo(360, 2));
        expect(freeDims.height, closeTo(1800, 3));
        expect(freeDims.isLandscape, isFalse);

        // Optional A4 preset changes formatting only, decoupled from detection.
        final a4Dims = PerspectiveCorrector.computeOutputDimensions(
          boundary: receipt,
          sourceWidth: 1000,
          sourceHeight: 2000,
          targetMode: DetectionMode.a4,
        );
        expect(a4Dims.naturalAspectRatio, closeTo(210.0 / 297.0, 0.02));

        // Proportional max-edge cap preserves aspect ratio without clipping.
        final capped = PerspectiveCorrector.computeOutputDimensions(
          boundary: DocumentBoundary.exactFullImage,
          sourceWidth: 6000,
          sourceHeight: 3000,
          maxOutputLongEdge: 4000,
        );
        expect(capped.width, 4000);
        expect(capped.height, closeTo(2000, 2));
      },
    );

    test(
      'orders heavily rotated diamond corners clockwise without collision',
      () {
        final ordered =
            DocumentBoundary.orderCornersClockwise(const <NormalizedPoint>[
              NormalizedPoint(0.5, 0.1),
              NormalizedPoint(0.9, 0.5),
              NormalizedPoint(0.1, 0.5),
              NormalizedPoint(0.5, 0.9),
            ]);
        expect(ordered.hasDistinctCorners(), isTrue);
        expect(ordered.isConvexAndValid, isTrue);
        expect(ordered.isSelfIntersecting, isFalse);
      },
    );

    test('warps free-format wide card preserving landscape proportions', () {
      final src = img.Image(width: 400, height: 300);
      img.fill(src, color: img.ColorRgb8(25, 25, 25));
      for (var y = 100; y < 200; y++) {
        for (var x = 40; x < 360; x++) {
          src.setPixelRgb(x, y, 240, 240, 240);
        }
      }
      final wideCard = _rect(40 / 399, 100 / 299, 360 / 399, 200 / 299);
      final warped = PerspectiveCorrector.warpImage(src, wideCard);
      expect(warped.width, closeTo(320, 3));
      expect(warped.height, closeTo(100, 3));
      expect(warped.width / warped.height, closeTo(3.2, 0.15));
    });

    test('rejects degenerate collinear homography cleanly', () {
      final src = img.Image(width: 100, height: 100);
      const degenerate = DocumentBoundary(
        topLeft: NormalizedPoint(0.1, 0.1),
        topRight: NormalizedPoint(0.3, 0.3),
        bottomRight: NormalizedPoint(0.6, 0.6),
        bottomLeft: NormalizedPoint(0.9, 0.9),
      );
      expect(degenerate.isConvexAndValid, isFalse);
      final result = PerspectiveCorrector.warpImage(src, degenerate);
      expect(result.width, 100);
      expect(result.height, 100);
    });
  });

  group('CameraCoordinateMapper & CornerTracker', () {
    test('maps preview boundary onto center-cropped still image accurately', () {
      final mapped = CameraCoordinateMapper.mapPreviewBoundaryToStillImage(
        previewBoundary: _rect(0.0, 0.0, 1.0, 1.0),
        previewAspect: 9.0 / 16.0, // narrower portrait preview
        stillAspect: 3.0 / 4.0, // wider 4:3 still capture
      );
      // Preview spans center 75% of the still width -> left edge shifts to ~0.125.
      expect(mapped.topLeft.x, closeTo(0.125, 0.01));
      expect(mapped.topRight.x, closeTo(0.875, 0.01));
      expect(mapped.topLeft.y, closeTo(0.0, 0.01));
    });

    test('respects manual override lock in CornerTracker', () {
      final tracker = CornerTracker();
      final manual = _rect(0.2, 0.2, 0.8, 0.8);
      tracker.setManualOverride(manual);
      final cand = DocumentCandidate(
        boundary: _rect(0.05, 0.05, 0.95, 0.95),
        score: 0.95,
        edgeSupport: 1,
        rectangularity: 1,
        strategy: 'otsu_paper',
      );
      expect(tracker.update(cand)!.topLeft.x, closeTo(0.2, 0.001));
      expect(tracker.hasManualOverride, isTrue);
    });
  });

  group('Persistent ScannerWorker Isolate & NativePdfRenderer Bridge', () {
    test(
      'runs live detection, still detection, and warp off the UI thread',
      () async {
        final worker = await ScannerWorker.spawn();
        try {
          final yBytes = Uint8List(96 * 128)..fillRange(0, 96 * 128, 35);
          for (var y = 16; y < 112; y++) {
            for (var x = 16; x < 80; x++) {
              yBytes[y * 96 + x] = 230;
            }
          }
          final live = await worker.analyzeLiveFrame(
            yBytes: yBytes,
            width: 96,
            height: 128,
            bytesPerRow: 96,
            sensorRotation: 0,
          );
          expect(live.dropped, isFalse);
          expect(live.candidate, isNotNull);

          final srcImg = img.Image(width: 160, height: 220);
          img.fill(srcImg, color: img.ColorRgb8(30, 30, 30));
          for (var y = 25; y < 195; y++) {
            for (var x = 22; x < 138; x++) {
              srcImg.setPixelRgb(x, y, 235, 235, 235);
            }
          }
          final jpg = Uint8List.fromList(img.encodeJpg(srcImg, quality: 92));
          final still = await worker.detectStillImage(imageBytes: jpg);
          expect(still.hasReliableDetection, isTrue);

          final warped = await worker.warpPerspective(
            sourceBytes: jpg,
            boundary: still.bestCandidate!.boundary,
          );
          expect(warped.length, greaterThan(100));
        } finally {
          await worker.dispose();
          expect(worker.isDisposed, isTrue);
        }
      },
    );

    test(
      'parses native PDF info & page rendering via MethodChannel mock',
      () async {
        const channel = MethodChannel('com.creativescan.app/pdf_renderer');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getPdfInfo') {
                return <String, Object?>{
                  'pageCount': 3,
                  'pages': <Map<String, Object?>>[
                    <String, Object?>{
                      'index': 0,
                      'width': 595.0,
                      'height': 842.0,
                    },
                    <String, Object?>{
                      'index': 1,
                      'width': 595.0,
                      'height': 842.0,
                    },
                    <String, Object?>{
                      'index': 2,
                      'width': 612.0,
                      'height': 792.0,
                    },
                  ],
                };
              }
              if (call.method == 'renderPage') {
                return Uint8List.fromList(<int>[0x89, 0x50, 0x4E, 0x47]);
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        const renderer = NativePdfRenderer();
        final info = await renderer.getPdfInfo('/tmp/sample.pdf');
        expect(info, isNotNull);
        expect(info!.pageCount, 3);
        expect(info.pages.last.widthPoints, 612.0);

        final png = await renderer.renderPage(
          filePath: '/tmp/sample.pdf',
          pageIndex: 0,
        );
        expect(png, isNotNull);
        expect(png!.first, 0x89);
      },
    );
  });
}
