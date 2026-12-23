import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/detection/edge_detection.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

/// Pure-Dart integer pixel point used during contour tracing.
class PixelPt {
  const PixelPt(this.x, this.y);
  final int x;
  final int y;
}

/// Extracted binary connected component plus its traced outer boundary.
class ConnectedRegion {
  const ConnectedRegion({
    required this.pixels,
    required this.boundary,
    required this.area,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.borderTouchCount,
  });

  final List<int> pixels;
  final List<PixelPt> boundary;
  final int area;
  final int minX;
  final int maxX;
  final int minY;
  final int maxY;
  final int borderTouchCount;

  double get boxArea =>
      math.max(1, (maxX - minX + 1) * (maxY - minY + 1)).toDouble();
  double get rectangularity => area / boxArea;
}

/// Pure-Dart contour tracing, convex hull, Douglas-Peucker (`approxPolyDP`),
/// 4-corner quadrilateral fitting, and subpixel gradient corner refinement.
abstract final class ContourExtractor {
  /// Finds connected foreground regions in a binary `0/1` [mask].
  static List<ConnectedRegion> findRegions(
    Uint8List mask,
    int w,
    int h, {
    required int minArea,
    required int maxArea,
  }) {
    final total = w * h;
    final visited = Uint8List(total);
    final queue = Queue<int>();
    final regions = <ConnectedRegion>[];

    for (var start = 0; start < total; start++) {
      if (mask[start] == 0 || visited[start] == 1) continue;
      visited[start] = 1;
      queue.clear();
      queue.add(start);
      final pixels = <int>[];
      final boundary = <PixelPt>[];

      var minX = w;
      var maxX = 0;
      var minY = h;
      var maxY = 0;
      var borderTouch = 0;

      while (queue.isNotEmpty) {
        final cur = queue.removeFirst();
        pixels.add(cur);
        final cx = cur % w;
        final cy = cur ~/ w;

        if (cx < minX) minX = cx;
        if (cx > maxX) maxX = cx;
        if (cy < minY) minY = cy;
        if (cy > maxY) maxY = cy;
        if (cx <= 1 || cx >= w - 2 || cy <= 1 || cy >= h - 2) {
          borderTouch++;
        }

        var isBoundary = cx == 0 || cx == w - 1 || cy == 0 || cy == h - 1;
        if (cx > 0) {
          final n = cur - 1;
          if (mask[n] == 0) {
            isBoundary = true;
          } else if (visited[n] == 0) {
            visited[n] = 1;
            queue.add(n);
          }
        }
        if (cx + 1 < w) {
          final n = cur + 1;
          if (mask[n] == 0) {
            isBoundary = true;
          } else if (visited[n] == 0) {
            visited[n] = 1;
            queue.add(n);
          }
        }
        if (cy > 0) {
          final n = cur - w;
          if (mask[n] == 0) {
            isBoundary = true;
          } else if (visited[n] == 0) {
            visited[n] = 1;
            queue.add(n);
          }
        }
        if (cy + 1 < h) {
          final n = cur + w;
          if (mask[n] == 0) {
            isBoundary = true;
          } else if (visited[n] == 0) {
            visited[n] = 1;
            queue.add(n);
          }
        }
        if (isBoundary) {
          boundary.add(PixelPt(cx, cy));
        }
      }

      if (pixels.length < minArea || pixels.length > maxArea) continue;
      regions.add(
        ConnectedRegion(
          pixels: pixels,
          boundary: boundary,
          area: pixels.length,
          minX: minX,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          borderTouchCount: borderTouch,
        ),
      );
    }
    return regions;
  }

  /// Extracts the enclosed region(s) bounded by a binary Canny edge mask by
  /// flood-filling from image border pixels into the exterior, then treating
  /// enclosed interior islands as foreground regions.
  static Uint8List fillEnclosedFromEdges(Uint8List edges, int w, int h) {
    final closed = EdgeDetector.dilate(edges, w, h);
    final total = w * h;
    final exterior = Uint8List(total);
    final queue = Queue<int>();

    void seed(int idx) {
      if (closed[idx] == 0 && exterior[idx] == 0) {
        exterior[idx] = 1;
        queue.add(idx);
      }
    }

    for (var x = 0; x < w; x++) {
      seed(x);
      seed((h - 1) * w + x);
    }
    for (var y = 0; y < h; y++) {
      seed(y * w);
      seed(y * w + (w - 1));
    }

    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      final cx = cur % w;
      final cy = cur ~/ w;
      if (cx > 0) seed(cur - 1);
      if (cx + 1 < w) seed(cur + 1);
      if (cy > 0) seed(cur - w);
      if (cy + 1 < h) seed(cur + w);
    }

    final filled = Uint8List(total);
    for (var i = 0; i < total; i++) {
      filled[i] = exterior[i] == 0 ? 1 : 0;
    }
    return EdgeDetector.morphOpen(filled, w, h);
  }

  /// Monotone-chain convex hull (counter-clockwise) of boundary points.
  static List<PixelPt> convexHull(List<PixelPt> points) {
    if (points.length <= 3) return List<PixelPt>.from(points);
    final sorted = List<PixelPt>.from(points)
      ..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));

    int cross(PixelPt o, PixelPt a, PixelPt b) =>
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);

    final lower = <PixelPt>[];
    for (final p in sorted) {
      while (lower.length >= 2 &&
          cross(lower[lower.length - 2], lower.last, p) <= 0) {
        lower.removeLast();
      }
      lower.add(p);
    }

    final upper = <PixelPt>[];
    for (var i = sorted.length - 1; i >= 0; i--) {
      final p = sorted[i];
      while (upper.length >= 2 &&
          cross(upper[upper.length - 2], upper.last, p) <= 0) {
        upper.removeLast();
      }
      upper.add(p);
    }

    lower.removeLast();
    upper.removeLast();
    return <PixelPt>[...lower, ...upper];
  }

  /// Fits the best 4-corner convex quadrilateral to a region's outer boundary
  /// using convex hull + iterative Ramer-Douglas-Peucker (`approxPolyDP`)
  /// epsilon sweep, with a max-area hull quadrilateral fallback for rounded
  /// corners (e.g., ID cards, curved notebook edges).
  static DocumentBoundary? fitQuadrilateral(
    List<PixelPt> boundaryPoints,
    int w,
    int h,
  ) {
    if (boundaryPoints.length < 4 || w < 2 || h < 2) return null;
    final hull = convexHull(boundaryPoints);
    if (hull.length < 4) return null;

    final wm1 = (w - 1).toDouble();
    final hm1 = (h - 1).toDouble();
    final perimeter = _polygonPerimeter(hull);
    if (perimeter < 4.0) return null;

    List<PixelPt>? bestQuad;

    // 1. Adaptive approxPolyDP sweep across epsilons from tight to loose.
    for (final frac in const <double>[
      0.015,
      0.025,
      0.035,
      0.05,
      0.07,
      0.09,
      0.12,
    ]) {
      final poly = approxPolyDpClosed(hull, perimeter * frac);
      if (poly.length == 4) {
        bestQuad = poly;
        break;
      }
      if (poly.length > 4 && poly.length <= 14) {
        final reduced = _reduceHullToQuad(poly);
        if (reduced != null && bestQuad == null) {
          bestQuad = reduced;
        }
      }
    }

    // 2. Fallback: pick the 4 hull vertices forming the largest convex quad.
    bestQuad ??= _reduceHullToQuad(hull);
    if (bestQuad == null || bestQuad.length != 4) return null;

    final normalized = bestQuad
        .map((p) => NormalizedPoint(p.x / wm1, p.y / hm1))
        .toList(growable: false);
    final ordered = DocumentBoundary.orderCornersClockwise(normalized);
    return ordered.isConvexAndValid ? ordered : null;
  }

  /// Closed-polygon Ramer-Douglas-Peucker simplification (`approxPolyDP`).
  static List<PixelPt> approxPolyDpClosed(List<PixelPt> hull, double epsilon) {
    if (hull.length <= 4) return hull;
    // Split closed loop at the two most distant points for symmetric pruning.
    var farIdx = 1;
    var maxD = -1.0;
    final p0 = hull[0];
    for (var i = 1; i < hull.length; i++) {
      final dx = (hull[i].x - p0.x).toDouble();
      final dy = (hull[i].y - p0.y).toDouble();
      final d = dx * dx + dy * dy;
      if (d > maxD) {
        maxD = d;
        farIdx = i;
      }
    }

    final firstHalf = _rdpOpen(hull.sublist(0, farIdx + 1), epsilon);
    final secondHalf = _rdpOpen(<PixelPt>[
      ...hull.sublist(farIdx),
      p0,
    ], epsilon);

    final merged = <PixelPt>[
      ...firstHalf.sublist(0, math.max(0, firstHalf.length - 1)),
      ...secondHalf.sublist(0, math.max(0, secondHalf.length - 1)),
    ];
    return merged.length >= 4 ? merged : hull;
  }

  /// Refines each corner toward the strongest nearby Sobel gradient peak
  /// within a small pixel window (subpixel quadratic-weighted centroid).
  static DocumentBoundary refineCornersSubpixel({
    required DocumentBoundary boundary,
    required SobelField sobel,
    int searchRadius = 2,
  }) {
    final wm1 = (sobel.width - 1).toDouble();
    final hm1 = (sobel.height - 1).toDouble();

    NormalizedPoint refine(NormalizedPoint p) {
      final cx = (p.x * wm1).round().clamp(1, sobel.width - 2);
      final cy = (p.y * hm1).round().clamp(1, sobel.height - 2);
      var weightSum = 0.0;
      var wx = 0.0;
      var wy = 0.0;

      for (var dy = -searchRadius; dy <= searchRadius; dy++) {
        final ny = cy + dy;
        if (ny <= 0 || ny >= sobel.height - 1) continue;
        for (var dx = -searchRadius; dx <= searchRadius; dx++) {
          final nx = cx + dx;
          if (nx <= 0 || nx >= sobel.width - 1) continue;
          final mag = sobel.magnitude[ny * sobel.width + nx];
          if (mag < 20.0) continue;
          // Prefer pixels close to original corner AND strong edge gradient.
          final distPenalty = 1.0 / (1.0 + 0.35 * (dx * dx + dy * dy));
          final w = mag * mag * distPenalty;
          wx += nx * w;
          wy += ny * w;
          weightSum += w;
        }
      }

      if (weightSum <= 0) return p;
      final rx = (wx / weightSum).clamp(0.0, wm1);
      final ry = (wy / weightSum).clamp(0.0, hm1);
      // Blend gently so refinement never pulls a corner far from the contour.
      return NormalizedPoint(
        (p.x * 0.45 + (rx / wm1) * 0.55).clamp(0.0, 1.0),
        (p.y * 0.45 + (ry / hm1) * 0.55).clamp(0.0, 1.0),
      );
    }

    final refined = DocumentBoundary.orderCornersClockwise(<NormalizedPoint>[
      refine(boundary.topLeft),
      refine(boundary.topRight),
      refine(boundary.bottomRight),
      refine(boundary.bottomLeft),
    ]);
    return refined.isConvexAndValid ? refined : boundary;
  }

  /// Reduces a convex hull with `>= 4` vertices to 4 corners by iteratively
  /// removing the vertex whose deletion loses the smallest triangle area.
  static List<PixelPt>? _reduceHullToQuad(List<PixelPt> hull) {
    if (hull.length < 4) return null;
    if (hull.length == 4) return hull;
    final work = List<PixelPt>.from(hull);

    while (work.length > 4) {
      var removeIdx = 0;
      var minArea = double.infinity;
      final n = work.length;
      for (var i = 0; i < n; i++) {
        final prev = work[(i - 1 + n) % n];
        final cur = work[i];
        final next = work[(i + 1) % n];
        final area2 =
            ((cur.x - prev.x) * (next.y - prev.y) -
                    (cur.y - prev.y) * (next.x - prev.x))
                .abs()
                .toDouble();
        if (area2 < minArea) {
          minArea = area2;
          removeIdx = i;
        }
      }
      work.removeAt(removeIdx);
    }
    return work;
  }

  static List<PixelPt> _rdpOpen(List<PixelPt> pts, double epsilon) {
    if (pts.length <= 2) return pts;
    var maxDist = -1.0;
    var index = 0;
    final start = pts.first;
    final end = pts.last;

    for (var i = 1; i < pts.length - 1; i++) {
      final d = _pointToSegmentDistance(pts[i], start, end);
      if (d > maxDist) {
        maxDist = d;
        index = i;
      }
    }

    if (maxDist > epsilon) {
      final left = _rdpOpen(pts.sublist(0, index + 1), epsilon);
      final right = _rdpOpen(pts.sublist(index), epsilon);
      return <PixelPt>[...left.sublist(0, left.length - 1), ...right];
    }
    return <PixelPt>[start, end];
  }

  static double _pointToSegmentDistance(PixelPt p, PixelPt a, PixelPt b) {
    final dx = (b.x - a.x).toDouble();
    final dy = (b.y - a.y).toDouble();
    final lenSq = dx * dx + dy * dy;
    if (lenSq == 0) {
      final px = (p.x - a.x).toDouble();
      final py = (p.y - a.y).toDouble();
      return math.sqrt(px * px + py * py);
    }
    final t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq).clamp(0.0, 1.0);
    final projX = a.x + t * dx;
    final projY = a.y + t * dy;
    final ex = p.x - projX;
    final ey = p.y - projY;
    return math.sqrt(ex * ex + ey * ey);
  }

  static double _polygonPerimeter(List<PixelPt> poly) {
    var sum = 0.0;
    for (var i = 0; i < poly.length; i++) {
      final a = poly[i];
      final b = poly[(i + 1) % poly.length];
      final dx = (b.x - a.x).toDouble();
      final dy = (b.y - a.y).toDouble();
      sum += math.sqrt(dx * dx + dy * dy);
    }
    return sum;
  }
}
