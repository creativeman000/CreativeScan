import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import 'package:creative_scan/app/router/app_routes.dart';
import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/core/utilities/format_utils.dart';
import 'package:creative_scan/core/widgets/state_views.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/entities/folder_record.dart';
import 'package:creative_scan/features/export/data/document_export_service.dart';

enum _LibraryFilter { all, favorites, folder, recycleBin }

enum _LibrarySort { newest, name, size }

/// Creative Scan v2 Document Library with Folders and "Export Folder as PDF".
class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key});

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _isGridView = true;
  bool _exportingFolder = false;
  _LibraryFilter _filter = _LibraryFilter.all;
  String? _selectedFolderId;
  String? _selectedFolderName;
  _LibrarySort _sort = _LibrarySort.newest;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<DocumentRecord> _filterAndSort(List<DocumentRecord> source) {
    final trimmed = _query.trim().toLowerCase();
    final filtered = source.where((doc) {
      if (_filter == _LibraryFilter.favorites && !doc.isFavorite) return false;
      if (_filter == _LibraryFilter.folder &&
          doc.folderId != _selectedFolderId) {
        return false;
      }
      if (trimmed.isNotEmpty && !doc.title.toLowerCase().contains(trimmed)) {
        return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      return switch (_sort) {
        _LibrarySort.newest => b.updatedAt.compareTo(a.updatedAt),
        _LibrarySort.name => a.title.toLowerCase().compareTo(
          b.title.toLowerCase(),
        ),
        _LibrarySort.size => b.fileSizeBytes.compareTo(a.fileSizeBytes),
      };
    });

    return filtered;
  }

  Future<void> _createFolderDialog() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. Bills, College Notes, IDs',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    final now = DateTime.now().toUtc();
    final folder = FolderRecord(
      id: const Uuid().v4(),
      name: name,
      createdAt: now,
      updatedAt: now,
    );
    await ref.read(documentRepositoryProvider).createFolder(folder);
    setState(() {
      _filter = _LibraryFilter.folder;
      _selectedFolderId = folder.id;
      _selectedFolderName = folder.name;
    });
  }

  Future<void> _exportFolderAsPdf() async {
    final folderId = _selectedFolderId;
    final folderName = _selectedFolderName ?? 'Folder';
    if (folderId == null || _exportingFolder) return;

    setState(() => _exportingFolder = true);
    try {
      final repo = ref.read(documentRepositoryProvider);
      final docs = await repo.getDocumentsInFolder(folderId);
      final allImages = <Uint8List>[];
      final allTexts = <String>[];
      for (final doc in docs) {
        final pages = await repo.getPagesForDocument(doc.id);
        for (final page in pages) {
          if (!page.isPdf) {
            final file = File(page.displayImagePath);
            if (await file.exists()) {
              allImages.add(await file.readAsBytes());
              allTexts.add(page.extractedOcrText ?? '');
            }
          }
        }
      }

      if (allImages.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No image pages in this folder to combine into PDF.'),
          ),
        );
        return;
      }

      final artifact = await const DocumentExportService().export(
        documentTitle: folderName,
        pageImages: allImages,
        pageOcrTexts: allTexts,
        format: ExportFormat.pdf,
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
        const SnackBar(content: Text('Could not export folder as PDF.')),
      );
    } finally {
      if (mounted) setState(() => _exportingFolder = false);
    }
  }

  Future<void> _confirmPermanentDelete(DocumentRecord doc) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete permanently'),
        content: Text(
          'Permanently delete "${doc.title}"? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref
        .read(documentRepositoryProvider)
        .permanentlyDeleteDocument(doc.id);
    ref.invalidate(storageUsageProvider);
  }

  @override
  Widget build(BuildContext context) {
    final isBin = _filter == _LibraryFilter.recycleBin;
    final isFolderView = _filter == _LibraryFilter.folder;
    final docsAsync = isBin
        ? ref.watch(deletedDocumentsProvider)
        : ref.watch(allDocumentsProvider);
    final foldersAsync = ref.watch(foldersProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isFolderView ? (_selectedFolderName ?? 'Folder') : 'Documents',
        ),
        actions: [
          IconButton(
            tooltip: 'New folder',
            onPressed: _createFolderDialog,
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
          IconButton(
            tooltip: _isGridView
                ? 'Switch to list view'
                : 'Switch to grid view',
            onPressed: () => setState(() => _isGridView = !_isGridView),
            icon: Icon(
              _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'Search documents by name',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _filter == _LibraryFilter.all,
                      onSelected: (_) => setState(() {
                        _filter = _LibraryFilter.all;
                        _selectedFolderId = null;
                      }),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Favorites'),
                      selected: _filter == _LibraryFilter.favorites,
                      onSelected: (_) => setState(() {
                        _filter = _LibraryFilter.favorites;
                        _selectedFolderId = null;
                      }),
                    ),
                    ...foldersAsync.maybeWhen(
                      data: (folders) => folders.map(
                        (f) => Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            avatar: const Icon(Icons.folder_rounded, size: 16),
                            label: Text(f.name),
                            selected: isFolderView && _selectedFolderId == f.id,
                            onSelected: (_) => setState(() {
                              _filter = _LibraryFilter.folder;
                              _selectedFolderId = f.id;
                              _selectedFolderName = f.name;
                            }),
                          ),
                        ),
                      ),
                      orElse: () => const <Widget>[],
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Recycle Bin'),
                      selected: isBin,
                      onSelected: (_) => setState(() {
                        _filter = _LibraryFilter.recycleBin;
                        _selectedFolderId = null;
                      }),
                    ),
                    const SizedBox(width: 10),
                    ChoiceChip(
                      label: const Text('Newest'),
                      selected: _sort == _LibrarySort.newest,
                      onSelected: (_) =>
                          setState(() => _sort = _LibrarySort.newest),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Name'),
                      selected: _sort == _LibrarySort.name,
                      onSelected: (_) =>
                          setState(() => _sort = _LibrarySort.name),
                    ),
                  ],
                ),
              ),
              if (isFolderView) ...[
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _exportingFolder ? null : _exportFolderAsPdf,
                    icon: _exportingFolder
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.picture_as_pdf_rounded),
                    label: Text(
                      _exportingFolder
                          ? 'Combining pages...'
                          : 'Export Folder as PDF',
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Expanded(
                child: docsAsync.when(
                  loading: () => const Center(
                    child: AppLoadingState(message: 'Loading local library...'),
                  ),
                  error: (error, stackTrace) => Center(
                    child: AppErrorState(
                      title: 'Unable to load library',
                      message: 'Could not read your saved documents.',
                      onRetry: () {
                        ref.invalidate(allDocumentsProvider);
                        ref.invalidate(deletedDocumentsProvider);
                      },
                    ),
                  ),
                  data: (docs) {
                    final visible = _filterAndSort(docs);
                    if (visible.isEmpty) {
                      return Center(
                        child: AppEmptyState(
                          icon: isBin
                              ? Icons.delete_outline_rounded
                              : (isFolderView
                                    ? Icons.folder_open_rounded
                                    : Icons.folder_open_rounded),
                          title: isBin
                              ? 'Recycle Bin is empty'
                              : (isFolderView
                                    ? 'This folder is empty'
                                    : (_query.isEmpty
                                          ? 'Your local library is empty'
                                          : 'No matching documents')),
                          message: isBin
                              ? 'Deleted documents stay here until restored '
                                    'or deleted permanently.'
                              : (isFolderView
                                    ? 'Open any document and tap Folder to move '
                                          'it here, then export all pages as one PDF.'
                                    : 'Tap Scan to capture a document or import '
                                          'photos and PDFs from Home.'),
                          actionLabel: isBin ? null : 'Open Scanner',
                          onAction: isBin
                              ? null
                              : () => context.go(AppRoutes.scan),
                        ),
                      );
                    }

                    if (_isGridView && !isBin) {
                      return GridView.builder(
                        cacheExtent: 500,
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 220,
                              crossAxisSpacing: AppSpacing.sm,
                              mainAxisSpacing: AppSpacing.sm,
                              childAspectRatio: 0.82,
                            ),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final doc = visible[index];
                          return _DocumentGridCard(
                            document: doc,
                            onTap: () => context.push(
                              '${AppRoutes.documentDetail}/${doc.id}',
                            ),
                          );
                        },
                      );
                    }

                    return ListView.separated(
                      cacheExtent: 500,
                      itemCount: visible.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: AppSpacing.xs),
                      itemBuilder: (context, index) {
                        final doc = visible[index];
                        if (isBin) {
                          return Card(
                            child: ListTile(
                              title: Text(
                                doc.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${doc.pageCount} page(s) • '
                                '${FormatUtils.formatBytes(doc.fileSizeBytes)}',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Restore',
                                    onPressed: () => ref
                                        .read(documentRepositoryProvider)
                                        .restoreFromRecycleBin(
                                          doc.id,
                                          DateTime.now().toUtc(),
                                        ),
                                    icon: const Icon(Icons.restore_rounded),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete permanently',
                                    onPressed: () =>
                                        _confirmPermanentDelete(doc),
                                    icon: const Icon(
                                      Icons.delete_forever_outlined,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        return _DocumentListTile(
                          document: doc,
                          onTap: () => context.push(
                            '${AppRoutes.documentDetail}/${doc.id}',
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentGridCard extends ConsumerWidget {
  const _DocumentGridCard({required this.document, required this.onTap});

  final DocumentRecord document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final thumbAsync = ref.watch(documentThumbnailProvider(document.id));

    return RepaintBoundary(
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: double.infinity,
                      child: thumbAsync.maybeWhen(
                        data: (path) => path != null
                            ? Image.file(
                                File(path),
                                fit: BoxFit.cover,
                                cacheWidth: 360,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.low,
                                errorBuilder: (context, error, stackTrace) =>
                                    ColoredBox(
                                      color: colorScheme.primaryContainer
                                          .withValues(alpha: 0.65),
                                      child: Icon(
                                        Icons.description_rounded,
                                        size: 40,
                                        color: colorScheme.primary,
                                      ),
                                    ),
                              )
                            : ColoredBox(
                                color: colorScheme.primaryContainer.withValues(
                                  alpha: 0.65,
                                ),
                                child: Icon(
                                  Icons.description_rounded,
                                  size: 40,
                                  color: colorScheme.primary,
                                ),
                              ),
                        orElse: () => ColoredBox(
                          color: colorScheme.primaryContainer.withValues(
                            alpha: 0.65,
                          ),
                          child: Icon(
                            Icons.description_rounded,
                            size: 40,
                            color: colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  document.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '${document.pageCount} pg • '
                  '${FormatUtils.formatBytes(document.fileSizeBytes)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DocumentListTile extends ConsumerWidget {
  const _DocumentListTile({required this.document, required this.onTap});

  final DocumentRecord document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final thumbAsync = ref.watch(documentThumbnailProvider(document.id));

    return RepaintBoundary(
      child: Card(
        child: ListTile(
          onTap: onTap,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 44,
              height: 44,
              child: thumbAsync.maybeWhen(
                data: (path) => path != null
                    ? Image.file(
                        File(path),
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.low,
                        errorBuilder: (context, error, stackTrace) =>
                            ColoredBox(
                              color: colorScheme.primaryContainer,
                              child: Icon(
                                Icons.description_rounded,
                                color: colorScheme.primary,
                              ),
                            ),
                      )
                    : ColoredBox(
                        color: colorScheme.primaryContainer,
                        child: Icon(
                          Icons.description_rounded,
                          color: colorScheme.primary,
                        ),
                      ),
                orElse: () => ColoredBox(
                  color: colorScheme.primaryContainer,
                  child: Icon(
                    Icons.description_rounded,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
          title: Text(
            document.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${document.pageCount} page(s) • '
            '${FormatUtils.formatBytes(document.fileSizeBytes)} • '
            '${FormatUtils.formatShortDate(document.updatedAt)}',
          ),
          trailing: Icon(
            document.isFavorite
                ? Icons.star_rounded
                : Icons.chevron_right_rounded,
            color: document.isFavorite
                ? const Color(0xFFD97706)
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
