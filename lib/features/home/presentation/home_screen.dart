import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:creative_scan/app/router/app_routes.dart';
import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/core/utilities/format_utils.dart';
import 'package:creative_scan/core/widgets/creative_scan_logo.dart';
import 'package:creative_scan/core/widgets/privacy_notice_card.dart';
import 'package:creative_scan/core/widgets/quick_action_tile.dart';
import 'package:creative_scan/core/widgets/section_header.dart';
import 'package:creative_scan/core/widgets/state_views.dart';
import 'package:creative_scan/core/widgets/status_badge.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/domain/entities/document_record.dart';

/// Home Dashboard with real working quick actions, live storage stats, and
/// clickable recent documents.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _importing = false;

  Future<void> _importGallery() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final doc = await ref
          .read(documentImportServiceProvider)
          .importFromGallery();
      ref.invalidate(storageUsageProvider);
      if (!mounted || doc == null) return;
      context.push('${AppRoutes.documentDetail}/${doc.id}');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not import gallery images.')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importPdf() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final doc = await ref.read(documentImportServiceProvider).importPdfFile();
      ref.invalidate(storageUsageProvider);
      if (!mounted || doc == null) return;
      context.push('${AppRoutes.documentDetail}/${doc.id}');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not import the selected PDF.')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recentDocsAsync = ref.watch(recentDocumentsProvider);
    final storageUsageAsync = ref.watch(storageUsageProvider);
    final privacy = ref.watch(privacySettingsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CreativeScanLogo(size: 32, borderRadius: 9),
            SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                AppConstants.appName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: AppSpacing.md),
            child: StatusBadge(
              label: 'Offline',
              icon: Icons.shield_outlined,
              tone: StatusBadgeTone.privacy,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            ListView(
              cacheExtent: 400,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.xl,
              ),
              children: [
                _SearchEntryCard(onTap: () => context.go(AppRoutes.documents)),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(title: 'Quick actions'),
                Row(
                  children: [
                    Expanded(
                      child: QuickActionTile(
                        icon: Icons.document_scanner_rounded,
                        label: 'Quick Scan',
                        subtitle: 'Open live camera scanner',
                        isPrimary: true,
                        onTap: () => context.go(AppRoutes.scan),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: QuickActionTile(
                        icon: Icons.photo_library_outlined,
                        label: 'Import Gallery',
                        subtitle: 'Pick one or more photos',
                        onTap: _importGallery,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: QuickActionTile(
                        icon: Icons.picture_as_pdf_outlined,
                        label: 'Import PDF',
                        subtitle: 'Add a PDF from your phone',
                        onTap: _importPdf,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: QuickActionTile(
                        icon: privacy.cloudBackupEnabled
                            ? Icons.enhanced_encryption_rounded
                            : Icons.cloud_off_outlined,
                        label: 'Cloud Backup',
                        subtitle: privacy.cloudBackupEnabled
                            ? 'Encrypted backup on'
                            : 'Off, stays on phone',
                        onTap: () => context.push(AppRoutes.cloud),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Card(
                  child: ListTile(
                    leading: Icon(
                      Icons.file_download_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: const Text('Export Center'),
                    subtitle: const Text(
                      'Export documents to PDF, Word, Excel, images, or ZIP',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.exportCenter),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(title: 'Storage & privacy status'),
                storageUsageAsync.when(
                  loading: () => const AppLoadingState(
                    message: 'Calculating private storage usage...',
                  ),
                  error: (error, stackTrace) => AppErrorState(
                    title: 'Storage unavailable',
                    message: 'Could not read private storage right now.',
                    onRetry: () => ref.invalidate(storageUsageProvider),
                  ),
                  data: (usage) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.storage_rounded,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Text(
                                  'Private device storage',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                              Text(
                                FormatUtils.formatBytes(usage.totalBytes),
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Docs ${FormatUtils.formatBytes(usage.documentsBytes)}'
                            '  •  Thumbnails ${FormatUtils.formatBytes(usage.thumbnailsBytes)}'
                            '  •  Temp ${FormatUtils.formatBytes(usage.tempBytes)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          const Wrap(
                            spacing: AppSpacing.xs,
                            runSpacing: AppSpacing.xs,
                            children: [
                              StatusBadge(
                                label: 'No ads or trackers',
                                icon: Icons.block_rounded,
                                tone: StatusBadgeTone.privacy,
                              ),
                              StatusBadge(
                                label: 'Cloud backup off',
                                icon: Icons.cloud_off_rounded,
                                tone: StatusBadgeTone.neutral,
                              ),
                              StatusBadge(
                                label: 'Encrypted backups ready',
                                icon: Icons.enhanced_encryption_outlined,
                                tone: StatusBadgeTone.privacy,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                SectionHeader(
                  title: 'Recent documents',
                  trailingLabel: 'View all',
                  onTrailingTap: () => context.go(AppRoutes.documents),
                ),
                recentDocsAsync.when(
                  loading: () => const AppLoadingState(
                    message: 'Loading local documents...',
                  ),
                  error: (error, stackTrace) => AppErrorState(
                    title: 'Database unavailable',
                    message: 'Could not load your saved documents.',
                    onRetry: () => ref.invalidate(recentDocumentsProvider),
                  ),
                  data: (documents) {
                    if (documents.isEmpty) {
                      return AppEmptyState(
                        icon: Icons.description_outlined,
                        title: 'No documents yet',
                        message:
                            'Scan a page with the camera or import from your '
                            'gallery or PDF files. Everything stays privately '
                            'on this device.',
                        actionLabel: 'Scan Now',
                        onAction: () => context.go(AppRoutes.scan),
                      );
                    }
                    return Column(
                      children: [
                        for (final doc in documents) ...[
                          _RecentDocumentTile(
                            document: doc,
                            onTap: () => context.push(
                              '${AppRoutes.documentDetail}/${doc.id}',
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                const PrivacyNoticeCard(
                  title: 'Works completely offline',
                  description:
                      'Creative Scan runs without a Google account. Optional '
                      'encrypted Google Drive backup stays off until you '
                      'create a recovery key and turn it on.',
                ),
              ],
            ),
            if (_importing)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.35),
                child: const Center(
                  child: Card(
                    child: Padding(
                      padding: EdgeInsets.all(AppSpacing.lg),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator.adaptive(),
                          SizedBox(width: AppSpacing.md),
                          Text('Importing privately...'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchEntryCard extends StatelessWidget {
  const _SearchEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 2,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Search local documents',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentDocumentTile extends ConsumerWidget {
  const _RecentDocumentTile({required this.document, required this.onTap});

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
            '${FormatUtils.formatRelativeDate(document.updatedAt)}',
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
