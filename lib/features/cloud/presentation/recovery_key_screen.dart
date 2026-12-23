import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';
import 'package:creative_scan/core/security/e2ee_crypto_service.dart';
import 'package:creative_scan/core/security/recovery_key_service.dart';
import 'package:creative_scan/core/security/secure_key_store.dart';
import 'package:creative_scan/data/database/database_providers.dart';
import 'package:creative_scan/features/cloud/data/encrypted_cloud_backup_service.dart';

final e2eeCryptoServiceProvider = Provider<E2eeCryptoService>((ref) {
  return E2eeCryptoService();
});

final recoveryKeyServiceProvider = Provider<RecoveryKeyService>((ref) {
  return RecoveryKeyService();
});

final secureKeyStoreProvider = Provider<SecureKeyStore>((ref) {
  return const FlutterSecureKeyStore();
});

/// Interactive Recovery Key setup & verification screen.
///
/// Generates a real 256-bit CSPRNG recovery key, stores the Master Vault Key
/// inside Android Keystore / iOS Keychain (never in SQLite or Drive), and
/// forces the user to verify the recovery key before Cloud Backup can unlock.
class RecoveryKeyScreen extends ConsumerStatefulWidget {
  const RecoveryKeyScreen({super.key});

  @override
  ConsumerState<RecoveryKeyScreen> createState() => _RecoveryKeyScreenState();
}

class _RecoveryKeyScreenState extends ConsumerState<RecoveryKeyScreen> {
  String? _generatedKey;
  bool _obscured = true;
  bool _acknowledged = false;
  bool _busy = false;
  String? _statusMessage;
  bool _verified = false;
  final TextEditingController _verifyController = TextEditingController();

  @override
  void dispose() {
    _verifyController.dispose();
    super.dispose();
  }

  EncryptedCloudBackupService _buildService() {
    return EncryptedCloudBackupService(
      cryptoService: ref.read(e2eeCryptoServiceProvider),
      recoveryKeyService: ref.read(recoveryKeyServiceProvider),
      keyStore: ref.read(secureKeyStoreProvider),
      cloudClient: MockCloudDriveClient(),
    );
  }

  Future<void> _generateKey() async {
    setState(() {
      _busy = true;
      _statusMessage = null;
      _verified = false;
    });
    try {
      final key = await _buildService().initializeVaultAndCreateRecoveryKey();
      if (!mounted) return;
      setState(() {
        _generatedKey = key;
        _obscured = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Could not access secure device keystore.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyKey() async {
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final ok = await _buildService().verifySavedRecoveryKey(
        _verifyController.text.trim(),
      );
      if (!mounted) return;
      if (ok) {
        ref
            .read(privacySettingsProvider.notifier)
            .markRecoveryKeyVerified(true);
        setState(() {
          _verified = true;
          _statusMessage =
              'Recovery key verified. Encrypted cloud backup is now unlocked '
              '(still OFF until you explicitly opt in).';
        });
      } else {
        setState(() {
          _statusMessage =
              'Recovery key does not match. Please double-check every group.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Recovery Key Setup')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Card(
              color: AppColors.warningContainer,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Your recovery key is NEVER uploaded in plaintext. '
                        'Losing both your device keys and this recovery key '
                        'may make encrypted backups permanently unrecoverable.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.onWarningContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Step 1 · Generate 256-bit Recovery Key',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Generated locally using a cryptographically secure random '
                      'generator and stored only as a SHA-256 fingerprint for '
                      'verification.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_generatedKey != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: SelectableText(
                          _obscured
                              ? '••••-••••-••••-••••-••••-••••'
                              : _generatedKey!,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          TextButton.icon(
                            onPressed: () =>
                                setState(() => _obscured = !_obscured),
                            icon: Icon(
                              _obscured
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            label: Text(_obscured ? 'Reveal' : 'Hide'),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: _generatedKey!),
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Recovery key copied. Store it offline.',
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded),
                            label: const Text('Copy'),
                          ),
                        ],
                      ),
                    ] else
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _generateKey,
                          icon: const Icon(Icons.key_rounded),
                          label: const Text('Generate Recovery Key'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_generatedKey != null) ...[
              const SizedBox(height: AppSpacing.md),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Step 2 · Verify Recovery Key',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _acknowledged,
                        onChanged: (v) =>
                            setState(() => _acknowledged = v ?? false),
                        title: const Text(
                          'I saved this key offline in a safe place.',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      TextField(
                        controller: _verifyController,
                        decoration: const InputDecoration(
                          labelText: 'Re-enter recovery key to verify',
                          hintText: 'XXXX-XXXX-XXXX-...',
                        ),
                        maxLines: 2,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: (_acknowledged && !_busy)
                              ? _verifyKey
                              : null,
                          child: const Text('Verify Recovery Key'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: AppSpacing.md),
              Card(
                color: _verified
                    ? AppColors.successContainer
                    : colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: _verified
                          ? AppColors.onSuccessContainer
                          : colorScheme.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
