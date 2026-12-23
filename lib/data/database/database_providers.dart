import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:creative_scan/core/services/private_storage_service.dart';
import 'package:creative_scan/data/database/app_database.dart';
import 'package:creative_scan/data/repositories/drift_document_repository.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/entities/folder_record.dart';
import 'package:creative_scan/domain/entities/privacy_settings.dart';
import 'package:creative_scan/domain/repositories/document_repository.dart';
import 'package:creative_scan/features/scanner/data/document_import_service.dart';

/// Singleton Drift database provider. Overridden in tests with an in-memory DB.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.defaults();
  ref.onDispose(db.close);
  return db;
});

/// Repository provider for document metadata and pages.
final documentRepositoryProvider = Provider<DocumentRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return DriftDocumentRepository(db);
});

/// App-private storage service provider.
final privateStorageServiceProvider = Provider<PrivateStorageService>((ref) {
  return const PathProviderPrivateStorageService();
});

/// Real gallery, PDF, and camera capture import service.
final documentImportServiceProvider = Provider<DocumentImportService>((ref) {
  return DocumentImportService(
    storageService: ref.watch(privateStorageServiceProvider),
    repository: ref.watch(documentRepositoryProvider),
  );
});

/// Reactive stream of recent active documents.
final recentDocumentsProvider = StreamProvider<List<DocumentRecord>>((ref) {
  final repo = ref.watch(documentRepositoryProvider);
  return repo.watchRecentDocuments(limit: 6);
});

/// Reactive stream of all active documents for the Documents library.
final allDocumentsProvider = StreamProvider<List<DocumentRecord>>((ref) {
  final repo = ref.watch(documentRepositoryProvider);
  return repo.watchAllDocuments(includeDeleted: false);
});

/// Reactive stream of deleted documents in the Recycle Bin.
final deletedDocumentsProvider = StreamProvider<List<DocumentRecord>>((ref) {
  final repo = ref.watch(documentRepositoryProvider);
  return repo.watchDeletedDocuments();
});

/// Reactive stream of user folders.
final foldersProvider = StreamProvider<List<FolderRecord>>((ref) {
  final repo = ref.watch(documentRepositoryProvider);
  return repo.watchFolders();
});

/// Snapshot of local app-private storage usage.
/// Deferred slightly so the initial frame renders immediately on cold start.
final storageUsageProvider = FutureProvider<StorageUsage>((ref) async {
  await Future<void>.delayed(const Duration(milliseconds: 220));
  final storage = ref.watch(privateStorageServiceProvider);
  return storage.calculateUsage();
});

/// Resolves the first thumbnail path for a document card.
final documentThumbnailProvider = FutureProvider.family<String?, String>((
  ref,
  documentId,
) {
  return ref
      .watch(documentRepositoryProvider)
      .getFirstThumbnailPath(documentId);
});

/// Privacy & cloud consent state (defaults strictly OFF for cloud backup).
class PrivacySettingsNotifier extends Notifier<PrivacySettings> {
  @override
  PrivacySettings build() => const PrivacySettings();

  void setWifiOnlyUploads(bool value) {
    state = state.copyWith(wifiOnlyUploads: value);
  }

  void markRecoveryKeyVerified(bool verified) {
    state = state.copyWith(recoveryKeyVerified: verified);
  }

  void setBiometricAppLockEnabled(bool enabled) {
    state = state.copyWith(biometricAppLockEnabled: enabled);
  }

  /// Cloud backup stays off until recovery key verification is complete.
  bool trySetCloudBackupEnabled(bool enabled) {
    if (enabled && !state.recoveryKeyVerified) {
      return false;
    }
    state = state.copyWith(cloudBackupEnabled: enabled);
    return true;
  }
}

final privacySettingsProvider =
    NotifierProvider<PrivacySettingsNotifier, PrivacySettings>(
      PrivacySettingsNotifier.new,
    );
