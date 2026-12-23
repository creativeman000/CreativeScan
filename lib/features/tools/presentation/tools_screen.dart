import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import 'package:creative_scan/app/router/app_routes.dart';
import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/core/utilities/format_utils.dart';
import 'package:creative_scan/core/widgets/section_header.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/features/tools/data/pdf_toolkit_service.dart';
import 'package:creative_scan/features/tools/presentation/signature_pad_screen.dart';

/// Creative Scan 3.0 Tools Hub — real offline PDF toolkit, ID card builder,
/// signature pad, duplicate finder, and encrypted Google Drive backup access.
class ToolsScreen extends ConsumerStatefulWidget {
  const ToolsScreen({super.key});

  @override
  ConsumerState<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends ConsumerState<ToolsScreen> {
  final PdfToolkitService _toolkit = const PdfToolkitService();
  bool _busy = false;

  Future<String> _writeExportFile(String fileName, Uint8List bytes) async {
    final docsDir = await ref
        .read(privateStorageServiceProvider)
        .documentsDirectory();
    final exportsDir = Directory(
      '${docsDir.parent.path}${Platform.pathSeparator}${AppConstants.exportsDirName}',
    );
    if (!await exportsDir.exists()) {
      await exportsDir.create(recursive: true);
    }
    final path = '${exportsDir.path}${Platform.pathSeparator}$fileName';
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  Future<void> _sharePdfBytes(String fileName, Uint8List bytes) async {
    if (!PdfToolkitService.isValidPdfBytes(bytes)) {
      throw StateError('Invalid PDF header');
    }
    final path = await _writeExportFile(fileName, bytes);
    if (!mounted) return;
    await SharePlus.instance.share(
      ShareParams(
        title: fileName,
        files: <XFile>[XFile(path, mimeType: 'application/pdf')],
      ),
    );
  }

  Future<void> _createTemplatePdf() async {
    final chosen = await showModalBottomSheet<DocumentTemplateType>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'Choose a PDF template',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final t in DocumentTemplateType.values)
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(t.label),
                onTap: () => Navigator.pop(context, t),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || _busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _toolkit.createTemplatePdf(chosen);
      await _sharePdfBytes('CreativeScan_${chosen.name}.pdf', bytes);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _buildIdCardPdf() async {
    final picker = ImagePicker();
    final front = await picker.pickImage(source: ImageSource.gallery);
    if (front == null || !mounted) return;
    final back = await picker.pickImage(source: ImageSource.gallery);
    if (back == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final pdf = await _toolkit.createIdCardFrontBackPdf(
        frontBytes: await front.readAsBytes(),
        backBytes: await back.readAsBytes(),
      );
      await _sharePdfBytes('CreativeScan_ID_Card.pdf', pdf);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _compressFirstDocPdf() async {
    final docs = await ref
        .read(documentRepositoryProvider)
        .watchAllDocuments()
        .first;
    if (!mounted) return;
    if (docs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Scan or import a document first.')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final repo = ref.read(documentRepositoryProvider);
      final pages = await repo.getPagesForDocument(docs.first.id);
      final imgs = <Uint8List>[];
      for (final p in pages) {
        if (!p.isPdf) {
          final f = File(p.displayImagePath);
          if (await f.exists()) imgs.add(await f.readAsBytes());
        }
      }
      if (imgs.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No image pages found to compress.')),
        );
        return;
      }
      final result = await _toolkit.createCompressedPdf(pageImages: imgs);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Compressed: ${FormatUtils.formatBytes(result.originalBytes)} → '
            '${FormatUtils.formatBytes(result.compressedBytes)}',
          ),
        ),
      );
      await _sharePdfBytes(
        '${docs.first.title.replaceAll(" ", "_")}_compressed.pdf',
        result.pdfBytes,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _findDuplicates() async {
    final groups = await ref
        .read(documentRepositoryProvider)
        .findDuplicateGroups();
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Duplicate Finder'),
        content: Text(
          groups.isEmpty
              ? 'No duplicate documents found using content fingerprints.'
              : 'Found ${groups.length} duplicate group(s) with identical file content.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Tools')),
      body: SafeArea(
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.xl,
              ),
              children: [
                const SectionHeader(title: 'PDF Toolkit'),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.file_download_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Export Center'),
                        subtitle: const Text('PDF, JPG, and PNG export'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => context.push(AppRoutes.exportCenter),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.compress_rounded,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Compress PDF'),
                        subtitle: const Text(
                          'Reduce size with before/after comparison',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _compressFirstDocPdf,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.note_add_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Create Template PDF'),
                        subtitle: const Text(
                          'A4, Letter, Lined Notes, ID sheet, Receipt layout',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _createTemplatePdf,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(title: 'Document Workflows'),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.badge_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('ID Card Layout (Front & Back)'),
                        subtitle: const Text(
                          'Combine front and back images onto one A4 PDF',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _buildIdCardPdf,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.draw_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Visual Signature Pad'),
                        subtitle: const Text(
                          'Draw and store a signature image privately',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<String?>(
                              builder: (_) => const SignaturePadScreen(),
                            ),
                          );
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.copy_all_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Find Duplicate Documents'),
                        subtitle: const Text(
                          'Compare real SHA-256 content hashes offline',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _findDuplicates,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(title: 'Cloud & Protection'),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.cloud_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Encrypted Google Drive Backup'),
                        subtitle: const Text(
                          'Off by default · requires verified recovery key',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => context.push(AppRoutes.cloud),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.key_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Recovery Key Setup'),
                        subtitle: const Text(
                          'Generate and verify your 256-bit recovery key',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => context.push(AppRoutes.recoveryKey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_busy)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.3),
                child: const Center(
                  child: CircularProgressIndicator.adaptive(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
