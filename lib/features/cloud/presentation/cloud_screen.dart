import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:creative_scan/app/router/app_routes.dart';
import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/core/widgets/privacy_notice_card.dart';
import 'package:creative_scan/core/widgets/section_header.dart';
import 'package:creative_scan/core/widgets/status_badge.dart';
import 'package:creative_scan/data/database/database_providers.dart';

/// Privacy-first Encrypted Google Drive Cloud screen with clean human text.
class CloudScreen extends ConsumerWidget {
  const CloudScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final privacy = ref.watch(privacySettingsProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cloud'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: StatusBadge(
              label: privacy.cloudBackupEnabled ? 'Encrypted On' : 'Backup Off',
              icon: privacy.cloudBackupEnabled
                  ? Icons.enhanced_encryption_rounded
                  : Icons.cloud_off_rounded,
              tone: privacy.cloudBackupEnabled
                  ? StatusBadgeTone.privacy
                  : StatusBadgeTone.neutral,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            Icons.enhanced_encryption_outlined,
                            color: colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Encrypted Google Drive backup',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                privacy.cloudBackupEnabled
                                    ? 'Enabled for encrypted backups only'
                                    : 'Disabled — app works offline without a Google account',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: privacy.cloudBackupEnabled,
                      onChanged: privacy.recoveryKeyVerified
                          ? (value) => ref
                                .read(privacySettingsProvider.notifier)
                                .trySetCloudBackupEnabled(value)
                          : null,
                      title: const Text('Enable encrypted backups'),
                      subtitle: Text(
                        privacy.recoveryKeyVerified
                            ? 'Recovery key verified. Connect your Google account '
                                  'when you are ready to back up.'
                            : 'Locked until you set up and verify your recovery key.',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: privacy.wifiOnlyUploads,
                      onChanged: (value) => ref
                          .read(privacySettingsProvider.notifier)
                          .setWifiOnlyUploads(value),
                      title: const Text('Wi-Fi only uploads'),
                      subtitle: const Text(
                        'Avoid using mobile data for encrypted backups.',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => context.push(AppRoutes.recoveryKey),
                        icon: Icon(
                          privacy.recoveryKeyVerified
                              ? Icons.verified_user_outlined
                              : Icons.key_rounded,
                        ),
                        label: Text(
                          privacy.recoveryKeyVerified
                              ? 'Manage Recovery Key'
                              : 'Set Up & Verify Recovery Key',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader(title: 'What Google Drive can and cannot see'),
            Card(
              child: Column(
                children: [
                  const ListTile(
                    leading: Icon(Icons.lock_outline_rounded),
                    title: Text('Stays private on your phone'),
                    subtitle: Text(
                      'Readable photos, extracted text, thumbnails, temp files, '
                      'document names, tags, passwords, and encryption keys.',
                    ),
                  ),
                  const Divider(height: 1),
                  const ListTile(
                    leading: Icon(Icons.visibility_outlined),
                    title: Text('Visible to Google Drive'),
                    subtitle: Text(
                      'Encrypted file sizes, upload times, random file IDs, '
                      'and normal Google account activity.',
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: const Text('Dedicated backup folder'),
                    subtitle: Text(
                      'Uses limited app-only folder access inside '
                      '${AppConstants.driveRootFolderName} '
                      '(${AppConstants.driveSubfolders.join(", ")}).',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            const PrivacyNoticeCard(
              title: 'Zero unencrypted uploads',
              description:
                  'Every document is encrypted on your phone with AES-256-GCM '
                  'before leaving the device. If encryption ever fails, the '
                  'upload stops safely and your local copy stays untouched.',
            ),
          ],
        ),
      ),
    );
  }
}
