import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'package:creative_scan/core/services/private_storage_service.dart';
import 'package:creative_scan/domain/entities/document_page_record.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/repositories/document_repository.dart';
import 'package:creative_scan/features/image_enhancement/data/image_processing_service.dart';
import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';
import 'package:creative_scan/features/scanner/data/native_pdf_renderer.dart';

/// Imports camera captures, gallery images, and PDF files into app-private
/// storage, computing real SHA-256 content hashes for duplicate detection.
class DocumentImportService {
  DocumentImportService({
    required this.storageService,
    required this.repository,
    this.imageProcessor = const ImageProcessingService(),
    this.pdfRenderer = const NativePdfRenderer(),
    ImagePicker? imagePicker,
    Uuid? uuid,
  }) : _imagePicker = imagePicker ?? ImagePicker(),
       _uuid = uuid ?? const Uuid();

  final PrivateStorageService storageService;
  final DocumentRepository repository;
  final ImageProcessingService imageProcessor;
  final PdfPageRenderer pdfRenderer;
  final ImagePicker _imagePicker;
  final Uuid _uuid;

  Future<DocumentRecord?> importFromGallery() async {
    final picked = await _imagePicker.pickMultiImage(imageQuality: 92);
    if (picked.isEmpty) return null;
    final label = picked.length == 1
        ? 'Gallery Scan ${DateFormat('d MMM HHmm').format(DateTime.now())}'
        : 'Gallery Batch (${picked.length}) ${DateFormat('d MMM').format(DateTime.now())}';
    return saveImageFiles(picked, title: label);
  }

  Future<DocumentRecord?> importPdfFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const <String>['pdf'],
    );
    if (files.isEmpty) return null;
    final picked = files.first;
    final sourcePath = picked.path;
    if (sourcePath == null) return null;

    final docsDir = await storageService.documentsDirectory();
    final now = DateTime.now().toUtc();
    final docId = _uuid.v4();
    final pageId = _uuid.v4();
    final sep = Platform.pathSeparator;
    final targetPath = '${docsDir.path}$sep$docId.pdf';
    final copied = await File(sourcePath).copy(targetPath);
    final fileLength = await copied.length();
    final hash = await _sha256File(copied);
    final pdfInfo = await pdfRenderer.getPdfInfo(targetPath);
    final realPageCount = (pdfInfo != null && pdfInfo.pageCount > 0)
        ? pdfInfo.pageCount
        : 1;
    final baseName = picked.name.replaceAll(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );

    final doc = DocumentRecord(
      id: docId,
      title: baseName.trim().isEmpty ? 'Imported PDF' : baseName.trim(),
      pageCount: realPageCount,
      fileSizeBytes: fileLength,
      revision: 1,
      documentType: 'pdf',
      contentHash: hash,
      createdAt: now,
      updatedAt: now,
    );
    final page = DocumentPageRecord(
      id: pageId,
      documentId: docId,
      pageIndex: 0,
      originalFilePath: targetPath,
      createdAt: now,
      updatedAt: now,
    );
    await repository.saveDocumentWithPages(doc, <DocumentPageRecord>[page]);
    return doc;
  }

  Future<DocumentRecord?> saveCapturedPages(
    List<XFile> captures, {
    required ScanMode mode,
  }) async {
    if (captures.isEmpty) return null;
    final stamp = DateFormat('d MMM HHmm').format(DateTime.now());
    return saveImageFiles(
      captures,
      title: '${mode.label} $stamp',
      documentType: mode.name,
    );
  }

  Future<DocumentRecord> saveImageFiles(
    List<XFile> files, {
    required String title,
    String documentType = 'document',
  }) async {
    final docsDir = await storageService.documentsDirectory();
    final thumbsDir = await storageService.thumbnailsDirectory();
    final sep = Platform.pathSeparator;
    final now = DateTime.now().toUtc();
    final docId = _uuid.v4();

    final pages = <DocumentPageRecord>[];
    final hashBuffer = BytesBuilder(copy: false);
    var totalBytes = 0;

    for (var i = 0; i < files.length; i++) {
      final pageId = _uuid.v4();
      final bytes = await files[i].readAsBytes();
      hashBuffer.add(bytes);
      final imagePath = '${docsDir.path}$sep${docId}_p${i + 1}.jpg';
      await File(imagePath).writeAsBytes(bytes, flush: true);
      totalBytes += bytes.length;

      String? thumbPath;
      try {
        final thumbBytes = await imageProcessor.createThumbnail(bytes);
        final candidateThumb = '${thumbsDir.path}$sep${docId}_p${i + 1}_t.jpg';
        await File(candidateThumb).writeAsBytes(thumbBytes, flush: true);
        thumbPath = candidateThumb;
        totalBytes += thumbBytes.length;
      } catch (_) {
        thumbPath = null;
      }

      pages.add(
        DocumentPageRecord(
          id: pageId,
          documentId: docId,
          pageIndex: i,
          originalFilePath: imagePath,
          thumbnailFilePath: thumbPath,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    final hash = await _sha256Hex(hashBuffer.toBytes());
    final doc = DocumentRecord(
      id: docId,
      title: title,
      pageCount: pages.length,
      fileSizeBytes: totalBytes,
      revision: 1,
      documentType: documentType,
      contentHash: hash,
      createdAt: now,
      updatedAt: now,
    );
    await repository.saveDocumentWithPages(doc, pages);
    return doc;
  }

  Future<String> _sha256File(File file) async {
    final sink = Sha256().newHashSink();
    await for (final chunk in file.openRead()) {
      sink.add(chunk);
    }
    sink.close();
    final digest = await sink.hash();
    return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<String> _sha256Hex(Uint8List bytes) async {
    final digest = await Sha256().hash(bytes);
    return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
