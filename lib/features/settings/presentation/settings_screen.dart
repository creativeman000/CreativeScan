import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:creative_scan/app/router/app_routes.dart';
import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/app/theme/theme_controller.dart';
import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/core/security/biometric_lock_service.dart';
import 'package:creative_scan/core/widgets/creative_scan_logo.dart';
import 'package:creative_scan/core/widgets/section_header.dart';
import 'package:creative_scan/core/widgets/status_badge.dart';
import 'package:creative_scan/data/database/database_providers.dart';

/// Settings screen with clean human text and working controls.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themePreference = ref.watch(themePreferenceProvider);
    final privacy = ref.watch(privacySettingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          children: [
            const SectionHeader(title: 'Appearance'),
            Card(
              child: RadioGroup<AppThemePreference>(
                groupValue: themePreference,
                onChanged: (value) {
                  if (value != null) {
                    ref
                        .read(themePreferenceProvider.notifier)
                        .setPreference(value);
                  }
                },
                child: Column(
                  children: [
                    for (
                      var i = 0;
                      i < AppThemePreference.values.length;
                      i++
                    ) ...[
                      RadioListTile<AppThemePreference>(
                        value: AppThemePreference.values[i],
                        title: Text(AppThemePreference.values[i].label),
                        subtitle: Text(
                          AppThemePreference.values[i].description,
                        ),
                      ),
                      if (i < AppThemePreference.values.length - 1)
                        const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader(title: 'Privacy & security'),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    value: privacy.wifiOnlyUploads,
                    onChanged: (value) {
                      ref
                          .read(privacySettingsProvider.notifier)
                          .setWifiOnlyUploads(value);
                    },
                    title: const Text('Wi-Fi only uploads'),
                    subtitle: const Text(
                      'Only upload encrypted backups when connected to Wi-Fi.',
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.fingerprint_rounded),
                    value: privacy.biometricAppLockEnabled,
                    onChanged: (value) async {
                      if (!value) {
                        ref
                            .read(privacySettingsProvider.notifier)
                            .setBiometricAppLockEnabled(false);
                        return;
                      }
                      final bio = BiometricLockService();
                      final supported = await bio.isSupported();
                      if (!context.mounted) return;
                      if (!supported) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Biometric or screen lock is not available on this phone.',
                            ),
                          ),
                        );
                        return;
                      }
                      final authed = await bio.authenticate();
                      if (!context.mounted) return;
                      if (authed) {
                        ref
                            .read(privacySettingsProvider.notifier)
                            .setBiometricAppLockEnabled(true);
                      }
                    },
                    title: const Text('Biometric app lock'),
                    subtitle: const Text(
                      'Protects opening the app. Separate from file encryption.',
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.enhanced_encryption_outlined),
                    title: const Text('Recovery Key & encryption'),
                    subtitle: Text(
                      privacy.recoveryKeyVerified
                          ? 'Recovery key verified and ready for encrypted backups.'
                          : 'Set up your recovery key to enable encrypted backups.',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.recoveryKey),
                  ),
                  const Divider(height: 1),
                  const ListTile(
                    leading: Icon(Icons.backup_outlined),
                    title: Text('Automatic phone backups'),
                    subtitle: Text(
                      'Turned off so unencrypted files are never copied silently.',
                    ),
                    trailing: StatusBadge(
                      label: 'Protected',
                      tone: StatusBadgeTone.privacy,
                    ),
                  ),
                  const Divider(height: 1),
                  const ListTile(
                    leading: Icon(Icons.share_outlined),
                    title: Text('Export & share notice'),
                    subtitle: Text(
                      'Files shared outside Creative Scan may be unencrypted '
                      'and controlled by other apps.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader(title: 'Storage & help'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: const Text('Clear temporary files'),
                    subtitle: const Text(
                      'Removes leftover processing cache from private storage.',
                    ),
                    trailing: OutlinedButton(
                      onPressed: () => _clearTempFiles(context, ref),
                      child: const Text('Clean'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.explore_outlined),
                    title: const Text('View welcome tour'),
                    subtitle: const Text('Replay the Creative Scan overview.'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.onboarding),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader(title: 'About'),
            const Card(
              child: Column(
                children: [
                  ListTile(
                    leading: CreativeScanLogo(size: 40, borderRadius: 10),
                    title: Text(AppConstants.appName),
                    subtitle: Text('Version ${AppConstants.appVersion}'),
                    trailing: StatusBadge(
                      label: 'Private',
                      tone: StatusBadgeTone.privacy,
                    ),
                  ),
                  Divider(height: 1),
                  ListTile(
                    leading: Icon(Icons.verified_user_outlined),
                    title: Text('No ads, analytics, or remote OCR'),
                    subtitle: Text(
                      'Scanning, filters, and text recognition run directly on your device.',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _clearTempFiles(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final removed = await ref
          .read(privateStorageServiceProvider)
          .clearTemporaryFiles();
      ref.invalidate(storageUsageProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            removed == 0
                ? 'Temporary storage is already clean.'
                : 'Removed $removed temporary file(s).',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not clear temporary files right now.'),
        ),
      );
    }
  }
}
