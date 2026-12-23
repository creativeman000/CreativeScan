/// Privacy and cloud-consent preferences.
///
/// Defaults are strictly privacy-first:
/// - Cloud backup is OFF until recovery key is verified and user opts in.
/// - Wi-Fi-only uploads default to ON.
/// - Ads, analytics, tracking, and remote OCR are permanently excluded.
class PrivacySettings {
  const PrivacySettings({
    this.cloudBackupEnabled = false,
    this.recoveryKeyVerified = false,
    this.wifiOnlyUploads = true,
    this.biometricAppLockEnabled = false,
    this.localFileEncryptionEnabled = false,
  });

  final bool cloudBackupEnabled;
  final bool recoveryKeyVerified;
  final bool wifiOnlyUploads;
  final bool biometricAppLockEnabled;
  final bool localFileEncryptionEnabled;

  /// Enforces the rule that cloud backup cannot be active without a verified
  /// recovery key.
  bool get canEnableCloudBackup => recoveryKeyVerified;

  PrivacySettings copyWith({
    bool? cloudBackupEnabled,
    bool? recoveryKeyVerified,
    bool? wifiOnlyUploads,
    bool? biometricAppLockEnabled,
    bool? localFileEncryptionEnabled,
  }) {
    final nextRecoveryVerified =
        recoveryKeyVerified ?? this.recoveryKeyVerified;
    final requestedBackup = cloudBackupEnabled ?? this.cloudBackupEnabled;

    return PrivacySettings(
      cloudBackupEnabled: nextRecoveryVerified ? requestedBackup : false,
      recoveryKeyVerified: nextRecoveryVerified,
      wifiOnlyUploads: wifiOnlyUploads ?? this.wifiOnlyUploads,
      biometricAppLockEnabled:
          biometricAppLockEnabled ?? this.biometricAppLockEnabled,
      localFileEncryptionEnabled:
          localFileEncryptionEnabled ?? this.localFileEncryptionEnabled,
    );
  }
}
