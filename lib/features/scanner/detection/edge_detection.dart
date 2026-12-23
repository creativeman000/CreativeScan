import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:creative_scan/features/scanner/detection/preprocessing.dart';

/// Result of Otsu global threshold analysis.
class OtsuStats {
  const OtsuStats({
    required this.threshold,
    required this.meanBg,
    required this.meanFg,
    required this.betweenClassVariance,
  });

  final int threshold;
  final double meanBg;
  final double meanFg;
  final double betweenClassVariance;

  double get contrastGap => meanFg - meanBg;
}

/// Sobel gradient magnitude and discrete direction map.
class SobelField {
  const SobelField({
    required this.magnitude,
    required this.gx,
    required this.gy,
    required this.width,
    required this.height,
    required this.maxMagnitude,
  });

  final Float32List magnitude;
  final Int16List gx;
  final Int16List gy;
  final int width;
  final int height;
  final double maxMagnitude;
}

/// Pure-Dart multi-strategy edge detection & binary segmentation toolkit.
abstract final class EdgeDetector {
  /// Computes Otsu optimal threshold separating dark and bright populations.
  static OtsuStats computeOtsu(Uint8List gray) {
    final total = gray.length;
    if (total == 0) {
      return const OtsuStats(
        threshold: 128,
        meanBg: 0,
        meanFg: 0,
        betweenClassVariance: 0,
      );
    }

    final hist = List<int>.filled(256, 0);
    for (var i = 0; i < total; i++) {
      hist[gray[i]]++;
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

    return OtsuStats(
      threshold: threshold,
      meanBg: meanBg,
      meanFg: meanFg,
      betweenClassVariance: maxVar,
    );
  }

  /// Computes Sobel X/Y gradients and Euclidean magnitude field.
  static SobelField computeSobel(Uint8List gray, int w, int h) {
    final total = w * h;
    final gx = Int16List(total);
    final gy = Int16List(total);
    final mag = Float32List(total);
    var maxMag = 0.0;

    for (var y = 1; y < h - 1; y++) {
      final row = y * w;
      final up = row - w;
      final dn = row + w;
      for (var x = 1; x < w - 1; x++) {
        final i = row + x;
        final sx =
            -gray[up + x - 1] +
            gray[up + x + 1] -
            2 * gray[row + x - 1] +
            2 * gray[row + x + 1] -
            gray[dn + x - 1] +
            gray[dn + x + 1];
        final sy =
            -gray[up + x - 1] -
            2 * gray[up + x] -
            gray[up + x + 1] +
            gray[dn + x - 1] +
            2 * gray[dn + x] +
            gray[dn + x + 1];
        gx[i] = sx;
        gy[i] = sy;
        final m = math.sqrt((sx * sx + sy * sy).toDouble());
        mag[i] = m;
        if (m > maxMag) maxMag = m;
      }
    }

    return SobelField(
      magnitude: mag,
      gx: gx,
      gy: gy,
      width: w,
      height: h,
      maxMagnitude: maxMag,
    );
  }

  /// Canny-style edge map: Sobel → non-maximum suppression → adaptive
  /// hysteresis double thresholding.
  ///
  /// Returns a binary `0/1` edge mask with thin continuous contours suitable
  /// for closed-region or boundary extraction even when paper and desk have
  /// similar average brightness.
  static Uint8List cannyEdges(SobelField sobel) {
    final w = sobel.width;
    final h = sobel.height;
    final total = w * h;
    if (sobel.maxMagnitude < 12.0) return Uint8List(total);

    // 1. Non-maximum suppression along 4 quantized directions.
    final nms = Float32List(total);
    final nonZero = <double>[];

    for (var y = 1; y < h - 1; y++) {
      final row = y * w;
      for (var x = 1; x < w - 1; x++) {
        final i = row + x;
        final m = sobel.magnitude[i];
        if (m < 8.0) continue;

        final ax = sobel.gx[i].abs();
        final ay = sobel.gy[i].abs();
        double n1;
        double n2;
        if (ax > ay * 2.414) {
          // 0 deg (horizontal gradient)
          n1 = sobel.magnitude[i - 1];
          n2 = sobel.magnitude[i + 1];
        } else if (ay > ax * 2.414) {
          // 90 deg (vertical gradient)
          n1 = sobel.magnitude[i - w];
          n2 = sobel.magnitude[i + w];
        } else if ((sobel.gx[i] >= 0) == (sobel.gy[i] >= 0)) {
          // 45 deg
          n1 = sobel.magnitude[i - w - 1];
          n2 = sobel.magnitude[i + w + 1];
        } else {
          // 135 deg
          n1 = sobel.magnitude[i - w + 1];
          n2 = sobel.magnitude[i + w - 1];
        }

        if (m >= n1 && m >= n2) {
          nms[i] = m;
          nonZero.add(m);
        }
      }
    }

    if (nonZero.isEmpty) return Uint8List(total);
    nonZero.sort();
    final hiIdx = (nonZero.length * 0.78).floor().clamp(0, nonZero.length - 1);
    final highThresh = math.max(24.0, nonZero[hiIdx]);
    final lowThresh = math.max(12.0, highThresh * 0.42);

    // 2. Hysteresis edge tracking (BFS from strong edges to connected weak edges).
    final edges = Uint8List(total);
    final queue = Queue<int>();
    for (var i = 0; i < total; i++) {
      if (nms[i] >= highThresh) {
        edges[i] = 1;
        queue.add(i);
      }
    }

    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      final cx = cur % w;
      final cy = cur ~/ w;
      for (var dy = -1; dy <= 1; dy++) {
        final ny = cy + dy;
        if (ny <= 0 || ny >= h - 1) continue;
        for (var dx = -1; dx <= 1; dx++) {
          if (dx == 0 && dy == 0) continue;
          final nx = cx + dx;
          if (nx <= 0 || nx >= w - 1) continue;
          final nIdx = ny * w + nx;
          if (edges[nIdx] == 0 && nms[nIdx] >= lowThresh) {
            edges[nIdx] = 1;
            queue.add(nIdx);
          }
        }
      }
    }
    return edges;
  }

  /// Binary mask produced by adaptive local mean thresholding (integral image).
  /// Excellent for uneven shadows and partially lit paper/notebooks.
  static Uint8List adaptiveThresholdMask(
    Uint8List gray,
    int w,
    int h, {
    int? windowRadius,
    int offset = 7,
    bool brightForeground = true,
  }) {
    final total = w * h;
    final r = windowRadius ?? math.max(4, math.min(w, h) ~/ 5);
    final integral = GrayscalePreprocessor.buildIntegralImage(gray, w, h);
    final iw = w + 1;
    final mask = Uint8List(total);

    for (var y = 0; y < h; y++) {
      final y0 = math.max(0, y - r);
      final y1 = math.min(h - 1, y + r);
      final iy0 = y0 * iw;
      final iy1 = (y1 + 1) * iw;
      for (var x = 0; x < w; x++) {
        final x0 = math.max(0, x - r);
        final x1 = math.min(w - 1, x + r);
        final count = (x1 - x0 + 1) * (y1 - y0 + 1);
        final sum =
            integral[iy1 + x1 + 1] -
            integral[iy0 + x1 + 1] -
            integral[iy1 + x0] +
            integral[iy0 + x0];
        final localMean = sum / count;
        final v = gray[y * w + x];
        final isFg = brightForeground
            ? v >= (localMean - offset)
            : v <= (localMean + offset);
        mask[y * w + x] = isFg ? 1 : 0;
      }
    }
    return mask;
  }

  /// 3x3 morphological dilation on a binary `0/1` mask.
  static Uint8List dilate(Uint8List src, int w, int h) {
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var hit = 0;
        for (var dy = -1; dy <= 1 && hit == 0; dy++) {
          final ny = y + dy;
          if (ny < 0 || ny >= h) continue;
          final row = ny * w;
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx;
            if (nx < 0 || nx >= w) continue;
            if (src[row + nx] == 1) {
              hit = 1;
              break;
            }
          }
        }
        out[y * w + x] = hit;
      }
    }
    return out;
  }

  /// 3x3 morphological erosion on a binary `0/1` mask.
  static Uint8List erode(Uint8List src, int w, int h) {
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var all = 1;
        for (var dy = -1; dy <= 1 && all == 1; dy++) {
          final ny = y + dy;
          if (ny < 0 || ny >= h) continue;
          final row = ny * w;
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx;
            if (nx < 0 || nx >= w) continue;
            if (src[row + nx] == 0) {
              all = 0;
              break;
            }
          }
        }
        out[y * w + x] = all;
      }
    }
    return out;
  }

  /// Morphological closing (dilate → erode): bridges printed text holes inside
  /// a document sheet and closes tiny gaps in edge maps.
  static Uint8List morphClose(Uint8List src, int w, int h) {
    return erode(dilate(src, w, h), w, h);
  }

  /// Morphological opening (erode → dilate): removes isolated background
  /// speckles and thin cables without distorting document silhouettes.
  static Uint8List morphOpen(Uint8List src, int w, int h) {
    return dilate(erode(src, w, h), w, h);
  }
}
