import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:creative_scan/core/security/pin_lock_service.dart';
import 'package:creative_scan/core/security/secure_key_store.dart';
import 'package:creative_scan/data/database/app_database.dart';
import 'package:creative_scan/data/repositories/drift_document_repository.dart';
import 'package:creative_scan/domain/entities/document_page_record.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/features/tools/data/pdf_toolkit_service.dart';
import 'package:creative_scan/features/tools/data/structured_field_parser.dart';

void main() {
  group('Creative Scan 3.0 Database v2, Search & Duplicate Detection', () {
    late AppDatabase db;
    late DriftDocumentRepository repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = DriftDocumentRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'searches title, tags, notes, and extracted OCR text offline',
      () async {
        final now = DateTime.utc(2026, 12, 20);
        final actualDoc = DocumentRecord(
          id: 'd-search',
          title: 'Scan 001',
          pageCount: 1,
          fileSizeBytes: 1024,
          revision: 1,
          tagsCsv: 'finance, tax',
          notes: 'Annual reimbursement form',
          contentHash: 'hash-aaa',
          createdAt: now,
          updatedAt: now,
        );
        final page = DocumentPageRecord(
          id: 'p-search',
          documentId: actualDoc.id,
          pageIndex: 0,
          originalFilePath: '/tmp/x.jpg',
          extractedOcrText: 'Invoice issued by Acme Corp ₹4500',
          createdAt: now,
          updatedAt: now,
        );

        await repo.saveDocumentWithPages(actualDoc, <DocumentPageRecord>[page]);
        expect((await repo.searchDocuments('finance')).length, 1);
        expect((await repo.searchDocuments('reimbursement')).length, 1);
        expect((await repo.searchDocuments('Acme Corp')).length, 1);
        expect(await repo.searchDocuments('missing-keyword'), isEmpty);
      },
    );

    test(
      'detects duplicates strictly by content hash, never filename alone',
      () async {
        final now = DateTime.utc(2026, 12, 20);
        await repo.upsertDocument(
          DocumentRecord(
            id: 'dup-1',
            title: 'Receipt.pdf',
            pageCount: 1,
            fileSizeBytes: 500,
            revision: 1,
            contentHash: 'same-hash',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await repo.upsertDocument(
          DocumentRecord(
            id: 'dup-2',
            title: 'Renamed Copy.pdf',
            pageCount: 1,
            fileSizeBytes: 500,
            revision: 1,
            contentHash: 'same-hash',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await repo.upsertDocument(
          DocumentRecord(
            id: 'unique-1',
            title: 'Receipt.pdf', // Same filename, different content!
            pageCount: 1,
            fileSizeBytes: 600,
            revision: 1,
            contentHash: 'different-hash',
            createdAt: now,
            updatedAt: now,
          ),
        );

        final groups = await repo.findDuplicateGroups();
        expect(groups.length, 1);
        expect(
          groups.first.map((d) => d.id),
          containsAll(<String>['dup-1', 'dup-2']),
        );
      },
    );

    test('supports pinning documents to top of recent list', () async {
      final now = DateTime.utc(2026, 12, 20);
      await repo.upsertDocument(
        DocumentRecord(
          id: 'old-pinned',
          title: 'Important ID',
          pageCount: 1,
          fileSizeBytes: 100,
          revision: 1,
          isPinned: true,
          createdAt: now.subtract(const Duration(days: 5)),
          updatedAt: now.subtract(const Duration(days: 5)),
        ),
      );
      await repo.upsertDocument(
        DocumentRecord(
          id: 'new-unpinned',
          title: 'Quick Note',
          pageCount: 1,
          fileSizeBytes: 100,
          revision: 1,
          createdAt: now,
          updatedAt: now,
        ),
      );
      final recent = await repo.watchRecentDocuments().first;
      expect(recent.first.id, 'old-pinned');
    });
  });

  group('PinLockService (salted SHA-256 in secure storage)', () {
    test(
      'stores salted hash, verifies correct PIN, and rejects wrong PIN',
      () async {
        final store = InMemorySecureKeyStore();
        final pinService = PinLockService(store);

        expect(await pinService.hasPin(), isFalse);
        await pinService.setPin('4829');
        expect(await pinService.hasPin(), isTrue);
        expect(await pinService.verifyPin('4829'), isTrue);
        expect(await pinService.verifyPin('0000'), isFalse);

        await pinService.removePin();
        expect(await pinService.hasPin(), isFalse);
      },
    );
  });

  group('PdfToolkitService & StructuredFieldParser', () {
    const toolkit = PdfToolkitService();

    test(
      'generates valid template, watermarked, ID card, and compressed PDFs',
      () async {
        final template = await toolkit.createTemplatePdf(
          DocumentTemplateType.linedNotes,
        );
        expect(PdfToolkitService.isValidPdfBytes(template), isTrue);

        final imgObj = img.Image(width: 120, height: 160);
        img.fill(imgObj, color: img.ColorRgb8(245, 245, 245));
        final jpgBytes = Uint8List.fromList(img.encodeJpg(imgObj, quality: 95));

        final idPdf = await toolkit.createIdCardFrontBackPdf(
          frontBytes: jpgBytes,
          backBytes: jpgBytes,
        );
        expect(PdfToolkitService.isValidPdfBytes(idPdf), isTrue);

        final wmPdf = await toolkit.createWatermarkedPdf(
          pageImages: <Uint8List>[jpgBytes],
          watermarkText: 'CONFIDENTIAL',
        );
        expect(PdfToolkitService.isValidPdfBytes(wmPdf), isTrue);

        final comp = await toolkit.createCompressedPdf(
          pageImages: <Uint8List>[jpgBytes],
        );
        expect(PdfToolkitService.isValidPdfBytes(comp.pdfBytes), isTrue);
        expect(comp.originalBytes, greaterThan(0));
      },
    );

    test('parses receipt and business card fields and formats CSV', () {
      final receipt = StructuredFieldParser.parseReceipt(
        'Fresh Mart\nDate: 20/12/2026\nMilk 60.00\nGrand Total: 345.50',
      );
      expect(receipt.merchant, 'Fresh Mart');
      expect(receipt.date, '20/12/2026');
      expect(receipt.totalAmount, '345.50');
      expect(receipt.hasUncertainFields, isFalse);
      expect(receipt.toCsv(), contains('"Fresh Mart","20/12/2026","345.50"'));

      final card = StructuredFieldParser.parseBusinessCard(
        'Aarav Kulkarni\nVertex Labs\naarav@vertexlabs.in\n+91 9876543210',
      );
      expect(card.name, 'Aarav Kulkarni');
      expect(card.company, 'Vertex Labs');
      expect(card.email, 'aarav@vertexlabs.in');
      expect(card.phone, '+91 9876543210');
    });
  });
}
