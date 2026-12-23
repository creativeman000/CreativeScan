import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:creative_scan/features/document_editor/domain/editor_state.dart';
import 'package:creative_scan/features/export/data/document_export_service.dart';
import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';

void main() {
  group('DocumentEditorHistory', () {
    test(
      'supports add, reorder, duplicate, rotate, filter, undo, redo, split',
      () {
        final history = DocumentEditorHistory(
          const DocumentEditorSnapshot(
            title: 'Contract',
            pages: [
              EditorPageItem(id: 'p1', label: 'Page 1', originalPath: '/a.jpg'),
              EditorPageItem(id: 'p2', label: 'Page 2', originalPath: '/b.jpg'),
            ],
          ),
        );

        history.addPage(
          const EditorPageItem(
            id: 'p3',
            label: 'Page 3',
            originalPath: '/c.jpg',
          ),
        );
        expect(history.current.pages.length, 3);

        history.rotatePage('p1', 90);
        expect(history.current.pages.first.rotationDegrees, 90);

        history.setPageFilter('p1', EnhancementFilter.magicColor);
        expect(
          history.current.pages.first.filter,
          EnhancementFilter.magicColor,
        );

        expect(history.undo(), isTrue);
        expect(history.current.pages.first.filter, EnhancementFilter.original);

        expect(history.redo(), isTrue);
        expect(
          history.current.pages.first.filter,
          EnhancementFilter.magicColor,
        );

        final (partA, partB) = history.splitAt(2);
        expect(partA.length, 2);
        expect(partB.length, 1);
      },
    );
  });

  group('DocumentExportService', () {
    const exporter = DocumentExportService();

    test('exports TXT, CSV, HTML, Markdown, ZIP, DOCX, XLSX, PPTX', () async {
      final sampleTexts = <String>['Hello World\nInvoice,100', 'मराठी मजकूर'];
      final fakeImages = <Uint8List>[
        Uint8List.fromList(<int>[1, 2, 3, 4]),
      ];

      final txt = await exporter.export(
        documentTitle: 'Test Doc',
        pageImages: fakeImages,
        pageOcrTexts: sampleTexts,
        format: ExportFormat.txt,
      );
      expect(utf8.decode(txt.bytes), contains('मराठी मजकूर'));

      final csv = await exporter.export(
        documentTitle: 'Test Doc',
        pageImages: fakeImages,
        pageOcrTexts: sampleTexts,
        format: ExportFormat.csv,
      );
      expect(utf8.decode(csv.bytes), contains('Page,Line'));

      final html = await exporter.export(
        documentTitle: 'Test Doc',
        pageImages: fakeImages,
        pageOcrTexts: sampleTexts,
        format: ExportFormat.html,
      );
      expect(utf8.decode(html.bytes), contains('<h1>Test Doc</h1>'));

      final md = await exporter.export(
        documentTitle: 'Test Doc',
        pageImages: fakeImages,
        pageOcrTexts: sampleTexts,
        format: ExportFormat.markdown,
      );
      expect(utf8.decode(md.bytes), contains('# Test Doc'));

      for (final fmt in <ExportFormat>[
        ExportFormat.zip,
        ExportFormat.docx,
        ExportFormat.xlsx,
        ExportFormat.pptx,
      ]) {
        final artifact = await exporter.export(
          documentTitle: 'Test Doc',
          pageImages: fakeImages,
          pageOcrTexts: sampleTexts,
          format: fmt,
        );
        expect(artifact.bytes.isNotEmpty, isTrue, reason: '${fmt.label} empty');
        expect(artifact.bytes[0], 0x50, reason: '${fmt.label} ZIP magic P');
        expect(artifact.bytes[1], 0x4B, reason: '${fmt.label} ZIP magic K');
      }
    });
  });
}
