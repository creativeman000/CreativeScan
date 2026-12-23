import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:creative_scan/data/database/app_database.dart';
import 'package:creative_scan/data/repositories/drift_document_repository.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/entities/folder_record.dart';

void main() {
  late AppDatabase db;
  late DriftDocumentRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = DriftDocumentRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('seeds privacy-first preferences on fresh database creation', () async {
    expect(await db.getPreference('cloud_backup_enabled'), 'false');
    expect(await db.getPreference('recovery_key_verified'), 'false');
    expect(await db.getPreference('wifi_only_uploads'), 'true');
    expect(await db.getPreference('biometric_app_lock_enabled'), 'false');
    expect(await db.getPreference('theme_preference'), 'system');
  });

  test(
    'supports upsert, favorites, storage sum, and recycle bin flow',
    () async {
      final now = DateTime.utc(2026, 12, 19, 10, 0);
      final doc = DocumentRecord(
        id: 'doc-001',
        title: 'Passport Scan',
        pageCount: 2,
        fileSizeBytes: 2048,
        revision: 1,
        isFavorite: true,
        createdAt: now,
        updatedAt: now,
      );

      await repo.upsertDocument(doc);
      expect(await repo.countActiveDocuments(), 1);
      expect(await repo.getTotalStorageBytes(), 2048);

      final favorites = await repo.getFavoriteDocuments();
      expect(favorites.length, 1);
      expect(favorites.first.syncState, DocumentSyncState.localOnly);

      await repo.moveToRecycleBin(doc.id, now.add(const Duration(minutes: 5)));
      expect(await repo.countActiveDocuments(), 0);
      expect(await repo.getTotalStorageBytes(), 0);

      await repo.restoreFromRecycleBin(
        doc.id,
        now.add(const Duration(minutes: 10)),
      );
      expect(await repo.countActiveDocuments(), 1);

      await repo.permanentlyDeleteDocument(doc.id);
      expect(await repo.countActiveDocuments(), 0);
    },
  );

  test(
    'creates folders, assigns documents, and safely deletes empty folder',
    () async {
      final now = DateTime.utc(2026, 12, 20, 12, 0);
      final folder = FolderRecord(
        id: 'fld-1',
        name: 'Bills',
        createdAt: now,
        updatedAt: now,
      );
      await repo.createFolder(folder);

      final doc1 = DocumentRecord(
        id: 'doc-bill-1',
        title: 'Electricity Bill',
        pageCount: 1,
        fileSizeBytes: 1000,
        revision: 1,
        createdAt: now,
        updatedAt: now,
      );
      final doc2 = DocumentRecord(
        id: 'doc-bill-2',
        title: 'Internet Bill',
        pageCount: 2,
        fileSizeBytes: 2000,
        revision: 1,
        createdAt: now,
        updatedAt: now,
      );
      await repo.upsertDocument(doc1);
      await repo.upsertDocument(doc2);
      await repo.moveDocumentToFolder(doc1.id, folder.id);
      await repo.moveDocumentToFolder(doc2.id, folder.id);

      final inFolder = await repo.getDocumentsInFolder(folder.id);
      expect(inFolder.length, 2);

      // Deleting folder keeps documents safe and unassigned.
      await repo.deleteFolder(folder.id);
      expect(await repo.countActiveDocuments(), 2);
      expect(await repo.getDocumentsInFolder(folder.id), isEmpty);
    },
  );
}
