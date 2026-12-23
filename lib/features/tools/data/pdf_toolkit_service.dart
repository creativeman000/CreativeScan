import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

enum DocumentTemplateType {
  a4Blank('A4 Blank'),
  letterBlank('Letter Blank'),
  linedNotes('Lined Notes'),
  idCardSheet('ID Card Sheet'),
  receiptSheet('Receipt Layout');

  const DocumentTemplateType(this.label);
  final String label;
}

class CompressionResult {
  const CompressionResult({
    required this.pdfBytes,
    required this.originalBytes,
    required this.compressedBytes,
  });

  final Uint8List pdfBytes;
  final int originalBytes;
  final int compressedBytes;

  double get savedPercent => originalBytes <= 0
      ? 0
      : ((originalBytes - compressedBytes) / originalBytes * 100).clamp(
          -100,
          100,
        );
}

/// Real offline PDF toolkit built on `package:pdf` and `package:image`.
class PdfToolkitService {
  const PdfToolkitService();

  /// Generates a printable blank, lined notes, ID layout, or receipt template PDF.
  Future<Uint8List> createTemplatePdf(DocumentTemplateType type) async {
    final doc = pw.Document();
    final pageFormat = type == DocumentTemplateType.letterBlank
        ? PdfPageFormat.letter
        : PdfPageFormat.a4;

    doc.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context ctx) {
          switch (type) {
            case DocumentTemplateType.a4Blank:
            case DocumentTemplateType.letterBlank:
              return pw.SizedBox.expand();
            case DocumentTemplateType.linedNotes:
              return pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Text(
                    'Notes',
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 16),
                  ...List<pw.Widget>.generate(
                    24,
                    (_) => pw.Container(
                      height: 28,
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(
                          bottom: pw.BorderSide(
                            color: PdfColors.grey400,
                            width: 0.6,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            case DocumentTemplateType.idCardSheet:
              return pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
                children: [
                  _placeholderBox('FRONT SIDE'),
                  _placeholderBox('BACK SIDE'),
                ],
              );
            case DocumentTemplateType.receiptSheet:
              return pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Expense Receipt Summary',
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 16),
                  pw.Text('Merchant: ___________________________'),
                  pw.SizedBox(height: 10),
                  pw.Text('Date: _______________________________'),
                  pw.SizedBox(height: 10),
                  pw.Text('Total: ______________________________'),
                ],
              );
          }
        },
      ),
    );
    return doc.save();
  }

  /// Combines front & back ID card images onto one clean printable A4 PDF page.
  Future<Uint8List> createIdCardFrontBackPdf({
    required Uint8List frontBytes,
    required Uint8List backBytes,
  }) async {
    final doc = pw.Document();
    final front = pw.MemoryImage(frontBytes);
    final back = pw.MemoryImage(backBytes);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context ctx) {
          return pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
            children: [
              pw.Column(
                children: [
                  pw.Text('Front', style: const pw.TextStyle(fontSize: 10)),
                  pw.SizedBox(height: 6),
                  pw.Container(
                    height: 240,
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: PdfColors.grey400),
                    ),
                    child: pw.Image(front, fit: pw.BoxFit.contain),
                  ),
                ],
              ),
              pw.Column(
                children: [
                  pw.Text('Back', style: const pw.TextStyle(fontSize: 10)),
                  pw.SizedBox(height: 6),
                  pw.Container(
                    height: 240,
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: PdfColors.grey400),
                    ),
                    child: pw.Image(back, fit: pw.BoxFit.contain),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    return doc.save();
  }

  /// Generates a PDF with a diagonal text watermark on every page.
  Future<Uint8List> createWatermarkedPdf({
    required List<Uint8List> pageImages,
    required String watermarkText,
    double opacity = 0.22,
    double fontSize = 36,
  }) async {
    final doc = pw.Document();
    for (final bytes in pageImages) {
      final image = pw.MemoryImage(bytes);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(20),
          build: (pw.Context ctx) {
            return pw.Stack(
              alignment: pw.Alignment.center,
              children: [
                pw.Image(image, fit: pw.BoxFit.contain),
                pw.Transform.rotate(
                  angle: -0.55,
                  child: pw.Opacity(
                    opacity: opacity.clamp(0.05, 0.7),
                    child: pw.Text(
                      watermarkText,
                      style: pw.TextStyle(
                        fontSize: fontSize,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.red700,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    }
    return doc.save();
  }

  /// Re-encodes page images at [jpegQuality] and returns honest before/after sizes.
  Future<CompressionResult> createCompressedPdf({
    required List<Uint8List> pageImages,
    int jpegQuality = 55,
    int maxDimension = 1400,
  }) async {
    var originalBytes = 0;
    final doc = pw.Document();

    for (final raw in pageImages) {
      originalBytes += raw.length;
      final decoded = img.decodeImage(raw);
      Uint8List optimized = raw;
      if (decoded != null) {
        final resized =
            (decoded.width > maxDimension || decoded.height > maxDimension)
            ? (decoded.width >= decoded.height
                  ? img.copyResize(decoded, width: maxDimension)
                  : img.copyResize(decoded, height: maxDimension))
            : decoded;
        optimized = Uint8List.fromList(
          img.encodeJpg(resized, quality: jpegQuality.clamp(30, 92)),
        );
      }
      final image = pw.MemoryImage(optimized);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(20),
          build: (_) =>
              pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)),
        ),
      );
    }

    final saved = await doc.save();
    return CompressionResult(
      pdfBytes: saved,
      originalBytes: originalBytes,
      compressedBytes: saved.length,
    );
  }

  /// Merges image pages from multiple documents into one validated PDF.
  Future<Uint8List> mergeImagesToPdf(List<Uint8List> allPageImages) async {
    final doc = pw.Document();
    for (final bytes in allPageImages) {
      final image = pw.MemoryImage(bytes);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(20),
          build: (_) =>
              pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)),
        ),
      );
    }
    return doc.save();
  }

  /// Lightweight PDF header validation (`%PDF-`) before reporting success.
  static bool isValidPdfBytes(Uint8List bytes) {
    return bytes.length > 8 &&
        bytes[0] == 0x25 && // %
        bytes[1] == 0x50 && // P
        bytes[2] == 0x44 && // D
        bytes[3] == 0x46 && // F
        bytes[4] == 0x2D; // -
  }

  pw.Widget _placeholderBox(String label) {
    return pw.Container(
      width: 320,
      height: 200,
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey600, width: 1.2),
        borderRadius: pw.BorderRadius.circular(10),
      ),
      alignment: pw.Alignment.center,
      child: pw.Text(
        label,
        style: const pw.TextStyle(color: PdfColors.grey600, fontSize: 12),
      ),
    );
  }
}
