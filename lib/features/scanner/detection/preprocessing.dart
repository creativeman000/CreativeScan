import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Pure-Dart preprocessing utilities for universal document detection:
/// - Resolution-aware downsampling (YUV420 luma & encoded image bytes)
/// - Gaussian 3x3 smoothing & noise reduction
/// - Percentile contrast normalization
/// - Integral-image illumination normalization (handles uneven shadows)
abstract final class GrayscalePreprocessor {
  /// Separable 3x3 Gaussian blur kernel `[1, 2, 1] / 4` (fast integer math).
  static Uint8List gaussianBlur3x3(Uint8List src, int w, int h) {
    if (w < 3 || h < 3 || src.length < w * h) return src;
    final tmp = Uint8List(w * h);
    final out = Uint8List(w * h);

    // Horizontal pass
    for (var y = 0; y < h; y++) {
      final row = y * w;
      tmp[row] = src[row];
      tmp[row + w - 1] = src[row + w - 1];
      for (var x = 1; x < w - 1; x++) {
        final i = row + x;
        tmp[i] = (src[i - 1] + (src[i] << 1) + src[i + 1] + 2) >> 2;
      }
    }

    // Vertical pass
    for (var x = 0; x < w; x++) {
      out[x] = tmp[x];
      out[(h - 1) * w + x] = tmp[(h - 1) * w + x];
      for (var y = 1; y < h - 1; y++) {
        final i = y * w + x;
        out[i] = (tmp[i - w] + (tmp[i] << 1) + tmp[i + w] + 2) >> 2;
      }
    }
    return out;
  }

  /// Percentile contrast normalization (`2%..98%`) into `[0..255]`.
  /// Gently stretches low-contrast scenes (cream paper, dim desks, newsprint).
  static Uint8List normalizeContrast(Uint8List src, {double clipRatio = 0.02}) {
    final len = src.length;
    if (len == 0) return src;
    final hist = List<int>.filled(256, 0);
    for (var i = 0; i < len; i++) {
      hist[src[i]]++;
    }

    final targetLow = (len * clipRatio).round();
    final targetHigh = (len * (1.0 - clipRatio)).round();

    var acc = 0;
    var lo = 0;
    for (var i = 0; i < 256; i++) {
      acc += hist[i];
      if (acc >= targetLow) {
        lo = i;
        break;
      }
    }
    acc = 0;
    var hi = 255;
    for (var i = 0; i < 256; i++) {
      acc += hist[i];
      if (acc >= targetHigh) {
        hi = i;
        break;
      }
    }

    final span = hi - lo;
    if (span < 12) {
      return Uint8List.fromList(src); // Flat frame — don't amplify noise.
    }

    final lut = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      lut[i] = (((i - lo) * 255) / span).round().clamp(0, 255);
    }

    final out = Uint8List(len);
    for (var i = 0; i < len; i++) {
      out[i] = lut[src[i]];
    }
    return out;
  }

  /// Builds an `(w + 1) x (h + 1)` summed-area table for O(1) box averages.
  static Int32List buildIntegralImage(Uint8List src, int w, int h) {
    final iw = w + 1;
    final integral = Int32List(iw * (h + 1));
    for (var y = 0; y < h; y++) {
      var rowSum = 0;
      final srcRow = y * w;
      final intRow = (y + 1) * iw;
      final prevRow = y * iw;
      for (var x = 0; x < w; x++) {
        rowSum += src[srcRow + x];
        integral[intRow + x + 1] = integral[prevRow + x + 1] + rowSum;
      }
    }
    return integral;
  }

  /// Illumination normalization using large-window integral-image division.
  /// Flattens uneven shadow gradients across paper while preserving edges.
  static Uint8List normalizeIllumination(
    Uint8List src,
    int w,
    int h, {
    int? windowRadius,
  }) {
    if (w < 8 || h < 8 || src.length < w * h) return src;
    final r = windowRadius ?? math.max(5, math.min(w, h) ~/ 4);
    final integral = buildIntegralImage(src, w, h);
    final iw = w + 1;
    final out = Uint8List(w * h);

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
        final val = src[y * w + x];
        final norm = localMean < 8.0
            ? val.toDouble()
            : (val * 180.0 / localMean);
        out[y * w + x] = norm.round().clamp(0, 255);
      }
    }
    return out;
  }

  /// Computes a compact luma frame preserving sensor aspect ratio (never forces
  /// a fixed 48x64 grid when input aspect ratio differs).
  static ({Uint8List pixels, int width, int height}) downsampleLumaPlane({
    required Uint8List yBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    int sensorRotation = 90,
    int maxLongEdge = 72,
  }) {
    final rotated = sensorRotation == 90 || sensorRotation == 270;
    final effectiveW = rotated ? height : width;
    final effectiveH = rotated ? width : height;
    final longEdge = math.max(effectiveW, effectiveH);
    final scale = longEdge > 0 ? math.min(1.0, maxLongEdge / longEdge) : 1.0;

    final gw = math.max(32, (effectiveW * scale).round());
    final gh = math.max(32, (effectiveH * scale).round());
    final pixels = Uint8List(gw * gh);

    final wm1 = math.max(1, width - 1);
    final hm1 = math.max(1, height - 1);
    final gwm1 = math.max(1, gw - 1);
    final ghm1 = math.max(1, gh - 1);

    for (var gy = 0; gy < gh; gy++) {
      final v = gy / ghm1;
      for (var gx = 0; gx < gw; gx++) {
        final u = gx / gwm1;

        double su;
        double sv;
        if (sensorRotation == 90) {
          su = v;
          sv = 1.0 - u;
        } else if (sensorRotation == 270) {
          su = 1.0 - v;
          sv = u;
        } else if (sensorRotation == 180) {
          su = 1.0 - u;
          sv = 1.0 - v;
        } else {
          su = u;
          sv = v;
        }

        final sx = (su * wm1).round().clamp(0, wm1);
        final sy = (sv * hm1).round().clamp(0, hm1);
        final idx = sy * bytesPerRow + sx;
        pixels[gy * gw + gx] = idx < yBytes.length ? yBytes[idx] : 0;
      }
    }

    return (pixels: pixels, width: gw, height: gh);
  }

  /// Decodes, bakes EXIF orientation, and downscales encoded image bytes.
  static ({Uint8List pixels, int width, int height}) downsampleImageBytes(
    Uint8List imageBytes, {
    int maxLongEdge = 160,
  }) {
    final raw = img.decodeImage(imageBytes);
    if (raw == null) {
      return (pixels: Uint8List(0), width: 0, height: 0);
    }
    final decoded = img.bakeOrientation(raw);
    final gw = decoded.width >= decoded.height
        ? math.min(maxLongEdge, decoded.width)
        : math.max(32, (maxLongEdge * decoded.width / decoded.height).round());
    final gh = decoded.height > decoded.width
        ? math.min(maxLongEdge, decoded.height)
        : math.max(32, (maxLongEdge * decoded.height / decoded.width).round());

    final small = img.copyResize(
      decoded,
      width: gw,
      height: gh,
      interpolation: img.Interpolation.average,
    );
    final pixels = Uint8List(gw * gh);
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        final p = small.getPixel(x, y);
        // Rec. 709 luma preserving contrast of colored paper vs desks.
        pixels[y * gw + x] = (0.2126 * p.r + 0.7152 * p.g + 0.0722 * p.b)
            .round()
            .clamp(0, 255);
      }
    }
    return (pixels: pixels, width: gw, height: gh);
  }
}
