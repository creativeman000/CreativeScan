import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:creative_scan/features/scanner/domain/detection_config.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

/// Configuration for perspective transformation output geometry & safety.
class PerspectiveOptions {
  const PerspectiveOptions({
    this.targetMode = DetectionMode.freeFormat,
    this.maxOutputLongEdge = 4800,
    this.minDimension = 32,
    this.borderFillR = 255,
    this.borderFillG = 255,
    this.borderFillB = 255,
  });

  final DetectionMode targetMode;
  final int maxOutputLongEdge;
  final int minDimension;
  final int borderFillR;
  final int borderFillG;
  final int borderFillB;
}

/// True four-point perspective correction using an inverse 3x3 planar homography
/// solved by Gaussian elimination with partial pivoting and bilinear sampling.
///
/// V4 P1 upgrades:
/// - Preserves natural free-format proportions via [DocumentOutputDimensions]
/// - Supports optional output paper presets (A3/A4/A5/Letter/Legal) decoupled
///   from detection
/// - Proportional max-edge cap (default `4800 px`) so aspect ratios never skew
/// - Matrix determinant / pivot ratio stability check rejecting near-singular quads
/// - Safe EXIF orientation baking on encoded byte inputs
/// - Explicit out-of-bounds border handling
class PerspectiveCorrector {
  const PerspectiveCorrector();

  /// Computes free-format (or preset-fitted) output dimensions without warping.
  static DocumentOutputDimensions computeOutputDimensions({
    required DocumentBoundary boundary,
    required int sourceWidth,
    required int sourceHeight,
    DetectionMode targetMode = DetectionMode.freeFormat,
    int maxOutputLongEdge = 4800,
  }) {
    return DocumentOutputDimensions.fromBoundary(
      boundary: DocumentBoundary.orderCornersClockwise(boundary.corners),
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      targetMode: targetMode,
      maxLongEdge: maxOutputLongEdge,
    );
  }

  /// Warps [sourceBytes] in a background isolate so [boundary] fills the output.
  Future<Uint8List> correctPerspective({
    required Uint8List sourceBytes,
    required DocumentBoundary boundary,
    int jpegQuality = 90,
    PerspectiveOptions options = const PerspectiveOptions(),
  }) {
    return Isolate.run(
      () => correctSync(
        sourceBytes: sourceBytes,
        boundary: boundary,
        jpegQuality: jpegQuality,
        options: options,
      ),
    );
  }

  /// Synchronous variant exposed for unit tests and persistent isolate workers.
  static Uint8List correctSync({
    required Uint8List sourceBytes,
    required DocumentBoundary boundary,
    int jpegQuality = 90,
    PerspectiveOptions options = const PerspectiveOptions(),
  }) {
    final raw = img.decodeImage(sourceBytes);
    if (raw == null) return sourceBytes;
    final decoded = img.bakeOrientation(raw);
    final warped = warpImage(decoded, boundary, options: options);
    return Uint8List.fromList(
      img.encodeJpg(warped, quality: jpegQuality.clamp(50, 100)),
    );
  }

  /// Warps a decoded [img.Image] using exact inverse homography + bilinear filtering.
  static img.Image warpImage(
    img.Image src,
    DocumentBoundary rawBoundary, {
    PerspectiveOptions options = const PerspectiveOptions(),
  }) {
    final boundary = DocumentBoundary.fromQuad(rawBoundary.toQuad());
    if (!boundary.isConvexAndValid) {
      return src;
    }

    final w = src.width.toDouble();
    final h = src.height.toDouble();

    final tl = HomographyPoint(
      boundary.topLeft.x * (w - 1),
      boundary.topLeft.y * (h - 1),
    );
    final tr = HomographyPoint(
      boundary.topRight.x * (w - 1),
      boundary.topRight.y * (h - 1),
    );
    final br = HomographyPoint(
      boundary.bottomRight.x * (w - 1),
      boundary.bottomRight.y * (h - 1),
    );
    final bl = HomographyPoint(
      boundary.bottomLeft.x * (w - 1),
      boundary.bottomLeft.y * (h - 1),
    );

    final dims = DocumentOutputDimensions.fromBoundary(
      boundary: boundary,
      sourceWidth: src.width,
      sourceHeight: src.height,
      targetMode: options.targetMode,
      minDimension: options.minDimension,
      maxLongEdge: options.maxOutputLongEdge,
    );
    final outW = dims.width;
    final outH = dims.height;

    final dstPts = <HomographyPoint>[
      const HomographyPoint(0, 0),
      HomographyPoint((outW - 1).toDouble(), 0),
      HomographyPoint((outW - 1).toDouble(), (outH - 1).toDouble()),
      HomographyPoint(0, (outH - 1).toDouble()),
    ];
    final srcPts = <HomographyPoint>[tl, tr, br, bl];
    final hMat = computeHomographyMatrix(dstPts, srcPts);
    if (hMat == null || !_isMatrixNumericallyStable(hMat)) return src;

    final out = img.Image(width: outW, height: outH);
    final maxX = (src.width - 1).toDouble();
    final maxY = (src.height - 1).toDouble();

    for (var y = 0; y < outH; y++) {
      for (var x = 0; x < outW; x++) {
        final denom = hMat[6] * x + hMat[7] * y + 1.0;
        if (denom.abs() < 1e-6) {
          out.setPixelRgba(
            x,
            y,
            options.borderFillR,
            options.borderFillG,
            options.borderFillB,
            255,
          );
          continue;
        }
        final sx = (hMat[0] * x + hMat[1] * y + hMat[2]) / denom;
        final sy = (hMat[3] * x + hMat[4] * y + hMat[5]) / denom;

        // Safe border fill when sampling outside the source image bounds.
        if (sx < -0.5 || sy < -0.5 || sx > maxX + 0.5 || sy > maxY + 0.5) {
          out.setPixelRgba(
            x,
            y,
            options.borderFillR,
            options.borderFillG,
            options.borderFillB,
            255,
          );
          continue;
        }

        final sampled = _sampleBilinear(src, sx, sy);
        out.setPixelRgba(x, y, sampled.$1, sampled.$2, sampled.$3, 255);
      }
    }
    return out;
  }

  /// Exposes the solved 8-coefficient homography (`h22 = 1.0`) for testing.
  static List<double>? computeHomographyMatrix(
    List<HomographyPoint> from,
    List<HomographyPoint> to,
  ) {
    final a = List<List<double>>.generate(8, (_) => List<double>.filled(9, 0));

    for (var i = 0; i < 4; i++) {
      final u = from[i].x;
      final v = from[i].y;
      final x = to[i].x;
      final y = to[i].y;

      final r1 = i * 2;
      a[r1][0] = u;
      a[r1][1] = v;
      a[r1][2] = 1;
      a[r1][6] = -u * x;
      a[r1][7] = -v * x;
      a[r1][8] = x;

      final r2 = r1 + 1;
      a[r2][3] = u;
      a[r2][4] = v;
      a[r2][5] = 1;
      a[r2][6] = -u * y;
      a[r2][7] = -v * y;
      a[r2][8] = y;
    }

    var minPivot = double.infinity;
    var maxPivot = 0.0;

    // Gaussian elimination with partial pivoting.
    for (var col = 0; col < 8; col++) {
      var pivotRow = col;
      var maxAbs = a[col][col].abs();
      for (var r = col + 1; r < 8; r++) {
        final v = a[r][col].abs();
        if (v > maxAbs) {
          maxAbs = v;
          pivotRow = r;
        }
      }
      if (maxAbs < 1e-10 || maxAbs.isNaN || maxAbs.isInfinite) return null;
      if (maxAbs < minPivot) minPivot = maxAbs;
      if (maxAbs > maxPivot) maxPivot = maxAbs;

      if (pivotRow != col) {
        final tmp = a[col];
        a[col] = a[pivotRow];
        a[pivotRow] = tmp;
      }

      final pivot = a[col][col];
      for (var c = col; c < 9; c++) {
        a[col][c] /= pivot;
      }

      for (var r = 0; r < 8; r++) {
        if (r == col) continue;
        final factor = a[r][col];
        if (factor == 0) continue;
        for (var c = col; c < 9; c++) {
          a[r][c] -= factor * a[col][c];
        }
      }
    }

    // Reject severely ill-conditioned degenerate systems.
    if (minPivot <= 0 || (maxPivot / minPivot) > 1e11) return null;

    final h = List<double>.generate(8, (i) => a[i][8]);
    for (final coeff in h) {
      if (coeff.isNaN || coeff.isInfinite) return null;
    }
    return h;
  }

  /// Validates the determinant of the 3x3 homography is well-conditioned.
  static bool _isMatrixNumericallyStable(List<double> h) {
    final det =
        h[0] * (h[4] * 1.0 - h[5] * h[7]) -
        h[1] * (h[3] * 1.0 - h[5] * h[6]) +
        h[2] * (h[3] * h[7] - h[4] * h[6]);
    return det.isFinite && det.abs() > 1e-7;
  }

  static (int, int, int) _sampleBilinear(img.Image src, double x, double y) {
    final cx = x.clamp(0.0, (src.width - 1).toDouble());
    final cy = y.clamp(0.0, (src.height - 1).toDouble());

    final x0 = cx.floor();
    final y0 = cy.floor();
    final x1 = math.min(x0 + 1, src.width - 1);
    final y1 = math.min(y0 + 1, src.height - 1);

    final fx = cx - x0;
    final fy = cy - y0;

    final p00 = src.getPixel(x0, y0);
    final p10 = src.getPixel(x1, y0);
    final p01 = src.getPixel(x0, y1);
    final p11 = src.getPixel(x1, y1);

    int blend(num c00, num c10, num c01, num c11) {
      final top = c00 * (1 - fx) + c10 * fx;
      final bot = c01 * (1 - fx) + c11 * fx;
      return (top * (1 - fy) + bot * fy).round().clamp(0, 255);
    }

    return (
      blend(p00.r, p10.r, p01.r, p11.r),
      blend(p00.g, p10.g, p01.g, p11.g),
      blend(p00.b, p10.b, p01.b, p11.b),
    );
  }
}

class HomographyPoint {
  const HomographyPoint(this.x, this.y);
  final double x;
  final double y;
}
