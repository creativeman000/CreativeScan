import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/core/widgets/privacy_notice_card.dart';
import 'package:creative_scan/core/widgets/section_header.dart';
import 'package:creative_scan/core/widgets/status_badge.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/features/export/data/document_export_service.dart';

/// Creative Scan v2 Export Center:
/// - **Available now:** PDF, JPG, PNG (with real generation + native share)
/// - **Coming soon:** all other formats clearly marked disabled
class ExportCenterScreen extends ConsumerStatefulWidget {
  const ExportCenterScreen({this.documentId, this.documentTitle, super.key});

  final String? documentId;
  final String? documentTitle;

  @override
  ConsumerState<ExportCenterScreen> createState() => _ExportCenterScreenState();
}

class _ExportCenterScreenState extends ConsumerState<ExportCenterScreen> {
  static const List<ExportFormat> _activeFormats = <ExportFormat>[
    ExportFormat.pdf,
    ExportFormat.jpg,
    ExportFormat.png,
  ];

  static const List<String> _comingSoonFormats = <String>[
    'Searchable PDF',
    'Word (DOCX)',
    'Excel (XLSX)',
    'PowerPoint (PPTX)',
    'WebP',
    'TIFF',
    'TXT',
    'CSV',
    'HTML',
    'Markdown',
    'ZIP',
  ];

  ExportFormat _selected = ExportFormat.pdf;
  PdfPagePreset _pagePreset = PdfPagePreset.a4;
  bool _landscape = false;
  bool _pageNumbers = true;
  bool _exporting = false;
  String? _activeDocId;
  String? _activeDocTitle;

  @override
  void initState() {
    super.initState();
    _activeDocId = widget.documentId;
    _activeDocTitle = widget.documentTitle;
  }

  Future<void> _exportAndShare() async {
    final docId = _activeDocId;
    if (docId == null || _exporting) return;

    setState(() => _exporting = true);
    try {
      final repo = ref.read(documentRepositoryProvider);
      final pages = await repo.getPagesForDocument(docId);
      final imageBytes = <Uint8List>[];
      final ocrTexts = <String>[];
      for (final page in pages) {
        if (!page.isPdf) {
          final file = File(page.displayImagePath);
          if (await file.exists()) {
            imageBytes.add(await file.readAsBytes());
          }
        }
        ocrTexts.add(page.extractedOcrText ?? '');
      }

      if (imageBytes.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No image pages available to export.')),
        );
        return;
      }

      final artifact = await const DocumentExportService().export(
        documentTitle: _activeDocTitle ?? 'Creative Scan Document',
        pageImages: imageBytes,
        pageOcrTexts: ocrTexts,
        format: _selected,
        pdfOptions: PdfExportOptions(
          pagePreset: _pagePreset,
          landscape: _landscape,
          includePageNumbers: _pageNumbers,
        ),
      );

      final docsDir = await ref
          .read(privateStorageServiceProvider)
          .documentsDirectory();
      final exportsDir = Directory(
        '${docsDir.parent.path}${Platform.pathSeparator}${AppConstants.exportsDirName}',
      );
      if (!await exportsDir.exists()) {
        await exportsDir.create(recursive: true);
      }
      final outPath =
          '${exportsDir.path}${Platform.pathSeparator}${artifact.fileName}';
      await File(outPath).writeAsBytes(artifact.bytes, flush: true);

      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          title: artifact.fileName,
          files: <XFile>[XFile(outPath, mimeType: artifact.mimeType)],
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Export failed. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final docsAsync = ref.watch(allDocumentsProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Export Center')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            const PrivacyNoticeCard(
              icon: Icons.warning_amber_rounded,
              title: 'Exported files may be unencrypted',
              description:
                  'When you share a file outside Creative Scan, other apps may '
                  'keep an unencrypted copy.',
            ),
            const SizedBox(height: AppSpacing.md),
            if (widget.documentId == null) ...[
              const SectionHeader(title: 'Choose a document'),
              docsAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => const Text('Could not load saved documents.'),
                data: (docs) {
                  if (docs.isEmpty) {
                    return const Card(
                      child: Padding(
                        padding: EdgeInsets.all(AppSpacing.md),
                        child: Text(
                          'Scan or import a document first to export it.',
                        ),
                      ),
                    );
                  }
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: docs.map((doc) {
                      return ChoiceChip(
                        label: Text(doc.title),
                        selected: _activeDocId == doc.id,
                        onSelected: (_) => setState(() {
                          _activeDocId = doc.id;
                          _activeDocTitle = doc.title;
                        }),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            const SectionHeader(title: 'Available formats'),
            Row(
              children: _activeFormats.map((format) {
                final isSelected = _selected == format;
                final icon = switch (format) {
                  ExportFormat.pdf => Icons.picture_as_pdf_rounded,
                  ExportFormat.jpg => Icons.image_rounded,
                  ExportFormat.png => Icons.photo_outlined,
                  _ => Icons.insert_drive_file_outlined,
                };
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: format == ExportFormat.png ? 0 : AppSpacing.xs,
                    ),
                    child: Material(
                      color: isSelected
                          ? colorScheme.primaryContainer
                          : colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => setState(() => _selected = format),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.md,
                            horizontal: AppSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isSelected
                                  ? colorScheme.primary
                                  : colorScheme.outlineVariant,
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                icon,
                                size: 30,
                                color: isSelected
                                    ? colorScheme.primary
                                    : colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                format.label,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            if (_selected == ExportFormat.pdf) ...[
              const SizedBox(height: AppSpacing.lg),
              const SectionHeader(title: 'PDF options'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        children: PdfPagePreset.values.map((preset) {
                          return ChoiceChip(
                            label: Text(preset.name.toUpperCase()),
                            selected: _pagePreset == preset,
                            onSelected: (_) =>
                                setState(() => _pagePreset = preset),
                          );
                        }).toList(),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _landscape,
                        onChanged: (v) => setState(() => _landscape = v),
                        title: const Text('Landscape orientation'),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _pageNumbers,
                        onChanged: (v) => setState(() => _pageNumbers = v),
                        title: const Text('Include page numbers'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: (_activeDocId == null || _exporting)
                    ? null
                    : _exportAndShare,
                icon: _exporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.ios_share_rounded),
                label: Text(
                  _exporting
                      ? 'Creating ${_selected.label}...'
                      : 'Export as ${_selected.label}',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            const SectionHeader(title: 'Coming soon'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _comingSoonFormats.map((label) {
                return Opacity(
                  opacity: 0.72,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(label),
                        const SizedBox(width: 8),
                        const StatusBadge(
                          label: 'Soon',
                          tone: StatusBadgeTone.neutral,
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
