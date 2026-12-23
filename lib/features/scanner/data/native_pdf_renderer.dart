import 'package:flutter/services.dart';

/// Metadata for one page inside a PDF document (points: 1/72 inch).
class PdfPageMetadata {
  const PdfPageMetadata({
    required this.index,
    required this.widthPoints,
    required this.heightPoints,
  });

  final int index;
  final double widthPoints;
  final double heightPoints;
}

/// Lightweight PDF metadata extracted without rasterizing or loading the whole
/// PDF into Dart memory.
class PdfDocumentInfo {
  const PdfDocumentInfo({required this.pageCount, required this.pages});

  final int pageCount;
  final List<PdfPageMetadata> pages;
}

/// Platform-agnostic interface for native page-by-page PDF rendering:
/// - Android: `android.graphics.pdf.PdfRenderer`
/// - iOS: `PDFKit` (`PDFDocument`)
///
/// Original PDF files are always opened read-only and never modified.
abstract interface class PdfPageRenderer {
  Future<PdfDocumentInfo?> getPdfInfo(String filePath);
  Future<Uint8List?> renderPage({
    required String filePath,
    required int pageIndex,
    int maxDimension = 1600,
  });
}

/// Default MethodChannel-backed native PDF renderer.
class NativePdfRenderer implements PdfPageRenderer {
  const NativePdfRenderer([
    this._channel = const MethodChannel('com.creativescan.app/pdf_renderer'),
  ]);

  final MethodChannel _channel;

  @override
  Future<PdfDocumentInfo?> getPdfInfo(String filePath) async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'getPdfInfo',
        <String, Object?>{'filePath': filePath},
      );
      if (raw == null) return null;
      final count = (raw['pageCount'] as num?)?.toInt() ?? 0;
      final rawPages = raw['pages'] as List<Object?>? ?? const <Object?>[];
      final pages = <PdfPageMetadata>[];
      for (var i = 0; i < rawPages.length; i++) {
        final item = rawPages[i];
        if (item is Map<Object?, Object?>) {
          pages.add(
            PdfPageMetadata(
              index: (item['index'] as num?)?.toInt() ?? i,
              widthPoints: (item['width'] as num?)?.toDouble() ?? 595.0,
              heightPoints: (item['height'] as num?)?.toDouble() ?? 842.0,
            ),
          );
        }
      }
      return PdfDocumentInfo(
        pageCount: count > 0 ? count : pages.length,
        pages: pages,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<Uint8List?> renderPage({
    required String filePath,
    required int pageIndex,
    int maxDimension = 1600,
  }) async {
    try {
      final bytes = await _channel
          .invokeMethod<Uint8List>('renderPage', <String, Object?>{
            'filePath': filePath,
            'pageIndex': pageIndex,
            'maxDimension': maxDimension.clamp(128, 4096),
          });
      return bytes;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
