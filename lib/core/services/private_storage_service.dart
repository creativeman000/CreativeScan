import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/core/errors/app_failure.dart';
import 'package:creative_scan/core/services/privacy_safe_logger.dart';

/// Snapshot of local app-private storage usage.
class StorageUsage {
  const StorageUsage({
    required this.documentsBytes,
    required this.thumbnailsBytes,
    required this.tempBytes,
  });

  static const StorageUsage empty = StorageUsage(
    documentsBytes: 0,
    thumbnailsBytes: 0,
    tempBytes: 0,
  );

  final int documentsBytes;
  final int thumbnailsBytes;
  final int tempBytes;

  int get totalBytes => documentsBytes + thumbnailsBytes + tempBytes;
}

/// Contract for managing app-private document, thumbnail, and temp directories.
abstract interface class PrivateStorageService {
  Future<Directory> documentsDirectory();
  Future<Directory> thumbnailsDirectory();
  Future<Directory> tempProcessingDirectory();
  Future<StorageUsage> calculateUsage();
  Future<int> clearTemporaryFiles();
}

/// Default app-private storage implementation using `path_provider`.
///
/// All files live inside the app's private support directory — never in shared
/// public gallery/downloads storage unless the user explicitly exports/shares.
/// OS backup exclusions are configured in Android XML rules; iOS
/// `NSURLIsExcludedFromBackupKey` and file-level encryption are scheduled for
/// Stages 3, 8, and 15.
class PathProviderPrivateStorageService implements PrivateStorageService {
  const PathProviderPrivateStorageService();

  Future<Directory> _ensureSubdir(String name) async {
    try {
      final base = await getApplicationSupportDirectory();
      final separator = Platform.pathSeparator;
      final dir = Directory('${base.path}$separator$name');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (e) {
      PrivacySafeLogger.error(
        'Storage',
        'Failed to resolve app-private subdirectory',
        error: e,
      );
      throw const StorageFailure(
        'Unable to access private app storage.',
        code: 'STORAGE_DIR_ERROR',
      );
    }
  }

  @override
  Future<Directory> documentsDirectory() =>
      _ensureSubdir(AppConstants.documentsDirName);

  @override
  Future<Directory> thumbnailsDirectory() =>
      _ensureSubdir(AppConstants.thumbnailsDirName);

  @override
  Future<Directory> tempProcessingDirectory() =>
      _ensureSubdir(AppConstants.tempDirName);

  @override
  Future<StorageUsage> calculateUsage() async {
    final docs = await documentsDirectory();
    final thumbs = await thumbnailsDirectory();
    final temp = await tempProcessingDirectory();
    return StorageUsage(
      documentsBytes: await _directorySizeBytes(docs),
      thumbnailsBytes: await _directorySizeBytes(thumbs),
      tempBytes: await _directorySizeBytes(temp),
    );
  }

  @override
  Future<int> clearTemporaryFiles() async {
    final temp = await tempProcessingDirectory();
    var removedCount = 0;
    try {
      if (await temp.exists()) {
        await for (final entity in temp.list(followLinks: false)) {
          await entity.delete(recursive: true);
          removedCount++;
        }
      }
    } catch (e) {
      PrivacySafeLogger.error(
        'Storage',
        'Failed to clean up temporary processing files',
        error: e,
      );
      throw const StorageFailure(
        'Could not clear temporary files.',
        code: 'TEMP_CLEANUP_ERROR',
      );
    }
    return removedCount;
  }

  Future<int> _directorySizeBytes(Directory directory) async {
    if (!await directory.exists()) return 0;
    var total = 0;
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }
}
