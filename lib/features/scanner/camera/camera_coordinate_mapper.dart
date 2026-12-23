import 'dart:ui';

import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/domain/scanner_models.dart';

/// Maps normalized document coordinates accurately across all 5 coordinate spaces:
/// 1. Camera sensor coordinates (`sensorRotation` degrees CW)
/// 2. Preview coordinates (portrait-normalized `[0..1]`)
/// 3. Screen / viewport coordinates (`BoxFit.cover` crop & front mirroring)
/// 4. Captured still-image coordinates (preview vs still aspect-ratio center crop)
/// 5. Crop-editor coordinates (`BoxFit.contain` image rectangle)
class CameraCoordinateMapper {
  const CameraCoordinateMapper._();

  /// Space 1 → Space 2: Rotates a sensor-space normalized point into upright
  /// portrait preview coordinates for [sensorRotationDegrees] (`0/90/180/270`).
  static NormalizedPoint sensorToPreview(
    NormalizedPoint sensorPoint, {
    required int sensorRotationDegrees,
    bool mirrorHorizontal = false,
  }) {
    final rot = ((sensorRotationDegrees % 360) + 360) % 360;
    double x;
    double y;
    switch (rot) {
      case 90:
        x = 1.0 - sensorPoint.y;
        y = sensorPoint.x;
      case 180:
        x = 1.0 - sensorPoint.x;
        y = 1.0 - sensorPoint.y;
      case 270:
        x = sensorPoint.y;
        y = 1.0 - sensorPoint.x;
      default:
        x = sensorPoint.x;
        y = sensorPoint.y;
    }
    if (mirrorHorizontal) x = 1.0 - x;
    return NormalizedPoint(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0));
  }

  /// Space 2 → Space 3: Maps a normalized `[0..1]` boundary in portrait preview
  /// space to screen pixel coordinates inside a `BoxFit.cover` viewport.
  static List<Offset> mapBoundaryToViewport({
    required DocumentBoundary boundary,
    required Size previewSizePortrait,
    required Size viewportSize,
    bool mirrorHorizontal = false,
  }) {
    if (previewSizePortrait.width <= 0 ||
        previewSizePortrait.height <= 0 ||
        viewportSize.width <= 0 ||
        viewportSize.height <= 0) {
      return boundary.corners
          .map(
            (p) => Offset(p.x * viewportSize.width, p.y * viewportSize.height),
          )
          .toList(growable: false);
    }

    final previewAspect =
        previewSizePortrait.width / previewSizePortrait.height;
    final viewportAspect = viewportSize.width / viewportSize.height;

    double scaleX;
    double scaleY;
    double offsetX = 0;
    double offsetY = 0;

    if (previewAspect > viewportAspect) {
      // Preview is wider than viewport: cropped left & right.
      scaleY = viewportSize.height;
      scaleX = viewportSize.height * previewAspect;
      offsetX = (viewportSize.width - scaleX) * 0.5;
    } else {
      // Preview is taller than viewport: cropped top & bottom.
      scaleX = viewportSize.width;
      scaleY = viewportSize.width / previewAspect;
      offsetY = (viewportSize.height - scaleY) * 0.5;
    }

    return boundary.corners
        .map((p) {
          final nx = mirrorHorizontal ? (1.0 - p.x) : p.x;
          return Offset(offsetX + nx * scaleX, offsetY + p.y * scaleY);
        })
        .toList(growable: false);
  }

  /// Space 4 ↔ Space 5: Computes rendered rect for a still image shown with
  /// `BoxFit.contain` inside the crop editor container.
  static Rect computeContainRect({
    required Size imageSize,
    required Size containerSize,
  }) {
    if (imageSize.width <= 0 || imageSize.height <= 0) {
      return Offset.zero & containerSize;
    }
    final imageAspect = imageSize.width / imageSize.height;
    final containerAspect = containerSize.width / containerSize.height;

    double drawW;
    double drawH;
    if (imageAspect > containerAspect) {
      drawW = containerSize.width;
      drawH = containerSize.width / imageAspect;
    } else {
      drawH = containerSize.height;
      drawW = containerSize.height * imageAspect;
    }

    final left = (containerSize.width - drawW) * 0.5;
    final top = (containerSize.height - drawH) * 0.5;
    return Rect.fromLTWH(left, top, drawW, drawH);
  }

  /// Space 2 → Space 4: Adjusts a preview boundary onto a captured still image
  /// when preview & capture aspect ratios differ (center-cropped sensors).
  static DocumentBoundary mapPreviewBoundaryToStillImage({
    required DocumentBoundary previewBoundary,
    required double previewAspect,
    required double stillAspect,
  }) {
    if (previewAspect <= 0 || stillAspect <= 0) return previewBoundary;
    if ((previewAspect - stillAspect).abs() < 0.01) return previewBoundary;

    NormalizedPoint remap(NormalizedPoint p) {
      var x = p.x;
      var y = p.y;
      if (previewAspect < stillAspect) {
        // Preview is narrower horizontally than still capture.
        final visibleRatio = previewAspect / stillAspect;
        final pad = (1.0 - visibleRatio) * 0.5;
        x = (pad + p.x * visibleRatio).clamp(0.0, 1.0);
      } else {
        // Preview is shorter vertically than still capture.
        final visibleRatio = stillAspect / previewAspect;
        final pad = (1.0 - visibleRatio) * 0.5;
        y = (pad + p.y * visibleRatio).clamp(0.0, 1.0);
      }
      return NormalizedPoint(x, y);
    }

    return DocumentBoundary.orderCornersClockwise(<NormalizedPoint>[
      remap(previewBoundary.topLeft),
      remap(previewBoundary.topRight),
      remap(previewBoundary.bottomRight),
      remap(previewBoundary.bottomLeft),
    ]);
  }

  /// Space 5 → Space 4: Converts a crop-editor local touch position to a
  /// clamped normalized still-image coordinate.
  static NormalizedPoint editorOffsetToNormalized({
    required Offset localPos,
    required Rect imageRect,
  }) {
    if (imageRect.width <= 0 || imageRect.height <= 0) {
      return const NormalizedPoint(0, 0);
    }
    return NormalizedPoint(
      ((localPos.dx - imageRect.left) / imageRect.width).clamp(0.0, 1.0),
      ((localPos.dy - imageRect.top) / imageRect.height).clamp(0.0, 1.0),
    );
  }

  /// Space 4 → Space 5: Converts a normalized still-image coordinate back to
  /// crop-editor canvas pixels.
  static Offset normalizedToEditorOffset({
    required NormalizedPoint point,
    required Rect imageRect,
  }) {
    return Offset(
      imageRect.left + point.x * imageRect.width,
      imageRect.top + point.y * imageRect.height,
    );
  }
}
