import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:creative_scan/app/router/app_routes.dart';
import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/utilities/format_utils.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/domain/entities/document_page_record.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/features/crop_editor/presentation/scan_editor_screen.dart';
import 'package:creative_scan/features/export/presentation/export_center_screen.dart';
import 'package:creative_scan/features/ocr/presentation/ocr_screen.dart';

/// Creative Scan v2 Document Preview with Edit Scan (crop, rotate, flip,
/// filters, adjust, text), Move to Folder, Favorite, Rename, OCR, Export,
/// and Recycle Bin deletion.
class DocumentPreviewScreen extends ConsumerStatefulWidget {
  const DocumentPreviewScreen({required this.documentId, super.key});

  final String documentId;

  @override
  ConsumerState<DocumentPreviewScreen> createState() =>
      _DocumentPreviewScreenState();
}

class _DocumentPreviewScreenState extends ConsumerState<DocumentPreviewScreen> {
  DocumentRecord? _doc;
  List<DocumentPageRecord> _pages = const <DocumentPageRecord>[];
  int _selectedPage = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(documentRepositoryProvider);
    final doc = await repo.getDocumentById(widget.documentId);
    final pages = await repo.getPagesForDocument(widget.documentId);
    if (!mounted) return;
    setState(() {
      _doc = doc;
      _pages = pages;
      _selectedPage = pages.isEmpty
          ? 0
          : _selectedPage.clamp(0, pages.length - 1);
      _loading = false;
    });
  }

  Future<void> _toggleFavorite() async {
    final doc = _doc;
    if (doc == null) return;
    await ref
        .read(documentRepositoryProvider)
        .setFavorite(doc.id, !doc.isFavorite);
    await _load();
  }

  Future<void> _rename() async {
    final doc = _doc;
    if (doc == null) return;
    final controller = TextEditingController(text: doc.title);
    final updated = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename document'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Document name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated == null || updated.isEmpty) return;
    await ref.read(documentRepositoryProvider).renameDocument(doc.id, updated);
    await _load();
  }

  Future<void> _moveToFolder() async {
    final doc = _doc;
    if (doc == null) return;
    final folders = await ref
        .read(documentRepositoryProvider)
        .watchFolders()
        .first;
    if (!mounted) return;

    final chosen = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'Move to folder',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.folder_off_outlined),
              title: const Text('No folder'),
              selected: doc.folderId == null,
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final folder in folders)
              ListTile(
                leading: const Icon(Icons.folder_rounded),
                title: Text(folder.name),
                selected: doc.folderId == folder.id,
                onTap: () => Navigator.pop(context, folder.id),
              ),
            if (folders.isEmpty)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'Create a folder in Documents to group multiple scans '
                  'and export them together as one PDF.',
                ),
              ),
          ],
        ),
      ),
    );

    if (chosen == null) return;
    await ref
        .read(documentRepositoryProvider)
        .moveDocumentToFolder(doc.id, chosen.isEmpty ? null : chosen);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          chosen.isEmpty ? 'Removed from folder.' : 'Moved to folder.',
        ),
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final doc = _doc;
    if (doc == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Move to Recycle Bin'),
        content: Text('Move "${doc.title}" to the Recycle Bin?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Move'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref
        .read(documentRepositoryProvider)
        .moveToRecycleBin(doc.id, DateTime.now().toUtc());
    if (!mounted) return;
    context.go(AppRoutes.documents);
  }

  @override
  Widget build(BuildContext context) {
    final doc = _doc;
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator.adaptive()),
      );
    }
    if (doc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Document')),
        body: const Center(child: Text('Document not found.')),
      );
    }

    final currentPage = _pages.isEmpty ? null : _pages[_selectedPage];

    return Scaffold(
      appBar: AppBar(
        title: Text(doc.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Move to folder',
            onPressed: _moveToFolder,
            icon: const Icon(Icons.drive_file_move_outlined),
          ),
          IconButton(
            tooltip: 'Rename',
            onPressed: _rename,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: doc.isFavorite ? 'Remove favorite' : 'Add favorite',
            onPressed: _toggleFavorite,
            icon: Icon(
              doc.isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
              color: doc.isFavorite ? const Color(0xFFD97706) : null,
            ),
          ),
          IconButton(
            tooltip: 'Move to Recycle Bin',
            onPressed: _confirmDelete,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: currentPage == null
                ? const Center(child: Text('No pages in this document.'))
                : currentPage.isPdf
                ? Center(
                    child: Card(
                      margin: const EdgeInsets.all(AppSpacing.xl),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.picture_as_pdf_rounded,
                              size: 64,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              doc.title,
                              style: Theme.of(context).textTheme.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Stored privately • '
                              '${FormatUtils.formatBytes(doc.fileSizeBytes)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: Center(
                      child: Image.file(
                        File(currentPage.displayImagePath),
                        key: ValueKey<String>(
                          '${currentPage.displayImagePath}-${currentPage.updatedAt.millisecondsSinceEpoch}',
                        ),
                        fit: BoxFit.contain,
                        cacheWidth: 1600,
                      ),
                    ),
                  ),
          ),
          if (_pages.length > 1)
            SizedBox(
              height: 68,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 8,
                ),
                scrollDirection: Axis.horizontal,
                itemCount: _pages.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final selected = index == _selectedPage;
                  final page = _pages[index];
                  return GestureDetector(
                    onTap: () => setState(() => _selectedPage = index),
                    child: Container(
                      width: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outlineVariant,
                          width: selected ? 2.5 : 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: page.isPdf
                          ? const Icon(Icons.picture_as_pdf_rounded, size: 22)
                          : Image.file(
                              File(
                                page.thumbnailFilePath ?? page.displayImagePath,
                              ),
                              fit: BoxFit.cover,
                            ),
                    ),
                  );
                },
              ),
            ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _ActionIcon(
                    icon: Icons.edit_rounded,
                    label: 'Edit',
                    onTap: currentPage == null || currentPage.isPdf
                        ? null
                        : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<bool>(
                                builder: (_) => ScanEditorScreen(
                                  documentTitle: doc.title,
                                  page: currentPage,
                                ),
                              ),
                            );
                            await _load();
                          },
                  ),
                  _ActionIcon(
                    icon: Icons.text_snippet_outlined,
                    label: 'Text',
                    onTap: currentPage == null || currentPage.isPdf
                        ? null
                        : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => OcrScreen(
                                  documentTitle: doc.title,
                                  page: currentPage,
                                ),
                              ),
                            );
                            await _load();
                          },
                  ),
                  _ActionIcon(
                    icon: Icons.folder_outlined,
                    label: 'Folder',
                    onTap: _moveToFolder,
                  ),
                  _ActionIcon(
                    icon: Icons.share_outlined,
                    label: 'Export',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ExportCenterScreen(
                            documentId: doc.id,
                            documentTitle: doc.title,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null
        ? Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.4)
        : Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, color: color)),
          ],
        ),
      ),
    );
  }
}
