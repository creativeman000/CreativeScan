import 'package:flutter_test/flutter_test.dart';

import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/domain/entities/privacy_settings.dart';

void main() {
  group('PrivacySettings defaults and consent gates', () {
    test('defaults keep cloud backup off and wi-fi-only on', () {
      const settings = PrivacySettings();
      expect(settings.cloudBackupEnabled, isFalse);
      expect(settings.recoveryKeyVerified, isFalse);
      expect(settings.wifiOnlyUploads, isTrue);
      expect(settings.biometricAppLockEnabled, isFalse);
      expect(settings.localFileEncryptionEnabled, isFalse);
      expect(settings.canEnableCloudBackup, isFalse);
    });

    test('prevents enabling cloud backup before recovery key verification', () {
      const initial = PrivacySettings();
      final attempted = initial.copyWith(cloudBackupEnabled: true);
      expect(attempted.cloudBackupEnabled, isFalse);
    });

    test(
      'allows enabling cloud backup only after recovery key is verified',
      () {
        const initial = PrivacySettings();
        final verified = initial.copyWith(recoveryKeyVerified: true);
        final enabled = verified.copyWith(cloudBackupEnabled: true);
        expect(enabled.canEnableCloudBackup, isTrue);
        expect(enabled.cloudBackupEnabled, isTrue);
      },
    );

    test('app privacy constants enforce zero ads and on-device OCR', () {
      expect(AppConstants.defaultCloudBackupEnabled, isFalse);
      expect(AppConstants.defaultWifiOnlyUploads, isTrue);
      expect(AppConstants.requiresRecoveryKeyBeforeCloudBackup, isTrue);
      expect(AppConstants.includesAdsOrAnalytics, isFalse);
      expect(AppConstants.usesRemoteOcr, isFalse);
    });
  });
}
