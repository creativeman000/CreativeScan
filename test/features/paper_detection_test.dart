import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:creative_scan/features/image_enhancement/data/image_processing_service.dart';

void main() {
  const gw = 48;
  const gh = 64;

  group('ImageProcessingService.detectPaperQuadInGrayGrid', () {
    test('detects a clear white paper rectangle on a dark desk', () {
      final grid = Uint8List(gw * gh)
        ..fillRange(0, gw * gh, 42); // Dark desk background
      for (var y = 10; y <= 52; y++) {
        for (var x = 8; x <= 39; x++) {
          grid[y * gw + x] = 228; // White paper sheet
        }
      }
      // Simulate dark printed text lines inside paper
      for (var y = 16; y <= 46; y += 5) {
        for (var x = 12; x <= 35; x++) {
          grid[y * gw + x] = 65;
        }
      }

      final result = ImageProcessingService.detectPaperQuadInGrayGrid(
        grid,
        gw,
        gh,
      );
      expect(result.isDocumentLikely, isTrue);
      expect(result.quad.topLeft.x, closeTo(8 / (gw - 1), 0.08));
      expect(result.quad.bottomRight.x, closeTo(39 / (gw - 1), 0.08));
      expect(result.quad.topLeft.y, closeTo(10 / (gh - 1), 0.08));
      expect(result.quad.bottomRight.y, closeTo(52 / (gh - 1), 0.08));
    });

    test('rejects a flat uniform wall or blank dim scene', () {
      final flatBright = Uint8List(gw * gh)..fillRange(0, gw * gh, 195);
      final flatDark = Uint8List(gw * gh)..fillRange(0, gw * gh, 55);

      expect(
        ImageProcessingService.detectPaperQuadInGrayGrid(
          flatBright,
          gw,
          gh,
        ).isDocumentLikely,
        isFalse,
      );
      expect(
        ImageProcessingService.detectPaperQuadInGrayGrid(
          flatDark,
          gw,
          gh,
        ).isDocumentLikely,
        isFalse,
      );
    });

    test('rejects random textured clutter (blanket, floor, foliage)', () {
      final rng = Random(42);
      final noise = Uint8List.fromList(
        List<int>.generate(gw * gh, (_) => rng.nextInt(256)),
      );

      expect(
        ImageProcessingService.detectPaperQuadInGrayGrid(
          noise,
          gw,
          gh,
        ).isDocumentLikely,
        isFalse,
      );
    });

    test('rejects an irregular L-shape / non-rectangular bright object', () {
      final grid = Uint8List(gw * gh)..fillRange(0, gw * gh, 40);
      // Thin vertical bar + bottom arm (low rectangularity < 0.68)
      for (var y = 8; y <= 56; y++) {
        for (var x = 8; x <= 14; x++) {
          grid[y * gw + x] = 225;
        }
      }
      for (var y = 48; y <= 56; y++) {
        for (var x = 8; x <= 40; x++) {
          grid[y * gw + x] = 225;
        }
      }

      expect(
        ImageProcessingService.detectPaperQuadInGrayGrid(
          grid,
          gw,
          gh,
        ).isDocumentLikely,
        isFalse,
      );
    });
  });
}
