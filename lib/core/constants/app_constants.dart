/// Application-wide constants for Creative Scan.
abstract final class AppConstants {
  static const String appName = 'Creative Scan';
  static const String packageId = 'com.creativescan.app';
  static const String currentStage = 'Creative Scan 4.0';
  static const String appVersion = '4.0.0';
  static const String logoAssetPath = 'assets/icons/creative_scan_logo_512.png';

  // Privacy-by-default invariants (never change without explicit user consent).
  static const bool defaultCloudBackupEnabled = false;
  static const bool defaultWifiOnlyUploads = true;
  static const bool requiresRecoveryKeyBeforeCloudBackup = true;
  static const bool includesAdsOrAnalytics = false;
  static const bool usesRemoteOcr = false;

  // App-private storage subdirectory names.
  static const String documentsDirName = 'documents';
  static const String thumbnailsDirName = 'thumbnails';
  static const String tempDirName = 'temp_processing';
  static const String exportsDirName = 'exports';
  static const String databaseFileName = 'creative_scan.db';

  // Google Drive encrypted backup layout (drive.file scope only).
  static const String driveRootFolderName = 'Creative Scan';
  static const List<String> driveSubfolders = <String>[
    'Documents',
    'PDFs',
    'Images',
    'Exports',
    'Backups',
  ];
  static const String plannedDriveScope =
      'https://www.googleapis.com/auth/drive.file';
}
