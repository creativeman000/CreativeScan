import 'package:drift/drift.dart';

import 'package:creative_scan/data/database/app_database.dart';
import 'package:creative_scan/domain/entities/document_page_record.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/entities/folder_record.dart';
import 'package:creative_scan/domain/repositories/document_repository.dart';

/// Drift-backed implementation of [DocumentRepository] (schemaVersion 2).
class DriftDocumentRepository implements DocumentRepository {
  const DriftDocumentRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<DocumentRecord>> watchRecentDocuments({int limit = 10}) {
    final query =
        (_db.select(_db.documents)
              ..where((tbl) => tbl.isDeleted.equals(false))
              ..orderBy([
                (tbl) => OrderingTerm.desc(tbl.isPinned),
                (tbl) => OrderingTerm.desc(tbl.updatedAt),
              ])
              ..limit(limit))
            .watch();

    return query.map((rows) => rows.map(_mapDocument).toList(growable: false));
  }

  @override
  Stream<List<DocumentRecord>> watchAllDocuments({
    bool includeDeleted = false,
  }) {
    final query = _db.select(_db.documents)
      ..orderBy([
        (tbl) => OrderingTerm.desc(tbl.isPinned),
        (tbl) => OrderingTerm.desc(tbl.updatedAt),
      ]);
    if (!includeDeleted) {
      query.where((tbl) => tbl.isDeleted.equals(false));
    }

    return query.watch().map(
      (rows) => rows.map(_mapDocument).toList(growable: false),
    );
  }

  @override
  Stream<List<DocumentRecord>> watchDeletedDocuments() {
    final query =
        (_db.select(_db.documents)
              ..where((tbl) => tbl.isDeleted.equals(true))
              ..orderBy([(tbl) => OrderingTerm.desc(tbl.deletedAt)]))
            .watch();

    return query.map((rows) => rows.map(_mapDocument).toList(growable: false));
  }

  @override
  Stream<List<FolderRecord>> watchFolders() {
    final query =
        (_db.select(_db.folders)
              ..where((tbl) => tbl.isDeleted.equals(false))
              ..orderBy([(tbl) => OrderingTerm.asc(tbl.name)]))
            .watch();

    return query.map(
      (rows) => rows
          .map(
            (r) => FolderRecord(
              id: r.id,
              name: r.name,
              isDeleted: r.isDeleted,
              createdAt: r.createdAt,
              updatedAt: r.updatedAt,
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Future<void> createFolder(FolderRecord folder) async {
    await _db
        .into(_db.folders)
        .insertOnConflictUpdate(
          FoldersCompanion(
            id: Value(folder.id),
            name: Value(folder.name),
            isDeleted: Value(folder.isDeleted),
            createdAt: Value(folder.createdAt),
            updatedAt: Value(folder.updatedAt),
          ),
        );
  }

  @override
  Future<void> deleteFolder(String folderId) async {
    await _db.transaction(() async {
      await (_db.update(_db.documents)
            ..where((tbl) => tbl.folderId.equals(folderId)))
          .write(const DocumentsCompanion(folderId: Value(null)));
      await (_db.delete(
        _db.folders,
      )..where((tbl) => tbl.id.equals(folderId))).go();
    });
  }

  @override
  Future<void> moveDocumentToFolder(String documentId, String? folderId) async {
    await (_db.update(
      _db.documents,
    )..where((tbl) => tbl.id.equals(documentId))).write(
      DocumentsCompanion(
        folderId: Value(folderId),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<List<DocumentRecord>> getDocumentsInFolder(String folderId) async {
    final rows =
        await (_db.select(_db.documents)
              ..where(
                (tbl) =>
                    tbl.isDeleted.equals(false) & tbl.folderId.equals(folderId),
              )
              ..orderBy([(tbl) => OrderingTerm.asc(tbl.createdAt)]))
            .get();
    return rows.map(_mapDocument).toList(growable: false);
  }

  @override
  Future<DocumentRecord?> getDocumentById(String documentId) async {
    final row = await (_db.select(
      _db.documents,
    )..where((tbl) => tbl.id.equals(documentId))).getSingleOrNull();
    return row == null ? null : _mapDocument(row);
  }

  @override
  Future<List<DocumentPageRecord>> getPagesForDocument(
    String documentId,
  ) async {
    final rows =
        await (_db.select(_db.documentPages)
              ..where((tbl) => tbl.documentId.equals(documentId))
              ..orderBy([(tbl) => OrderingTerm.asc(tbl.pageIndex)]))
            .get();
    return rows.map(_mapPage).toList(growable: false);
  }

  @override
  Future<String?> getFirstThumbnailPath(String documentId) async {
    final row =
        await (_db.select(_db.documentPages)
              ..where((tbl) => tbl.documentId.equals(documentId))
              ..orderBy([(tbl) => OrderingTerm.asc(tbl.pageIndex)])
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    if (row.thumbnailFilePath != null) return row.thumbnailFilePath;
    if (row.processedFilePath != null) return row.processedFilePath;
    return row.originalFilePath.toLowerCase().endsWith('.pdf')
        ? null
        : row.originalFilePath;
  }

  @override
  Future<List<DocumentRecord>> getFavoriteDocuments() async {
    final rows =
        await (_db.select(_db.documents)
              ..where(
                (tbl) =>
                    tbl.isDeleted.equals(false) & tbl.isFavorite.equals(true),
              )
              ..orderBy([(tbl) => OrderingTerm.desc(tbl.updatedAt)]))
            .get();

    return rows.map(_mapDocument).toList(growable: false);
  }

  /// Fast local offline search across title, tags, notes, and extracted OCR text.
  @override
  Future<List<DocumentRecord>> searchDocuments(String query) async {
    final needle = query.trim().toLowerCase();
    final activeRows =
        await (_db.select(_db.documents)
              ..where((tbl) => tbl.isDeleted.equals(false))
              ..orderBy([
                (tbl) => OrderingTerm.desc(tbl.isPinned),
                (tbl) => OrderingTerm.desc(tbl.updatedAt),
              ]))
            .get();

    if (needle.isEmpty) {
      return activeRows.map(_mapDocument).toList(growable: false);
    }

    final ocrMatches = <String>{};
    final pages = await _db.select(_db.documentPages).get();
    for (final p in pages) {
      final text = p.extractedOcrText;
      if (text != null && text.toLowerCase().contains(needle)) {
        ocrMatches.add(p.documentId);
      }
    }

    return activeRows
        .where((doc) {
          return doc.title.toLowerCase().contains(needle) ||
              doc.tagsCsv.toLowerCase().contains(needle) ||
              (doc.notes?.toLowerCase().contains(needle) ?? false) ||
              ocrMatches.contains(doc.id);
        })
        .map(_mapDocument)
        .toList(growable: false);
  }

  /// Detects true byte-identical duplicate documents using SHA-256 `contentHash`
  /// — never relies solely on filenames.
  @override
  Future<List<List<DocumentRecord>>> findDuplicateGroups() async {
    final activeRows = await (_db.select(
      _db.documents,
    )..where((tbl) => tbl.isDeleted.equals(false))).get();

    final byHash = <String, List<DocumentRecord>>{};
    for (final row in activeRows) {
      final hash = row.contentHash;
      if (hash == null || hash.isEmpty) continue;
      byHash.putIfAbsent(hash, () => <DocumentRecord>[]).add(_mapDocument(row));
    }

    return byHash.values.where((group) => group.length > 1).toList();
  }

  @override
  Future<int> getTotalStorageBytes() async {
    final rows = await (_db.select(
      _db.documents,
    )..where((tbl) => tbl.isDeleted.equals(false))).get();

    return rows.fold<int>(0, (sum, row) => sum + row.fileSizeBytes);
  }

  @override
  Future<int> countActiveDocuments() async {
    final rows = await (_db.select(
      _db.documents,
    )..where((tbl) => tbl.isDeleted.equals(false))).get();

    return rows.length;
  }

  @override
  Future<void> upsertDocument(DocumentRecord document) async {
    await _db
        .into(_db.documents)
        .insertOnConflictUpdate(
          DocumentsCompanion(
            id: Value(document.id),
            title: Value(document.title),
            folderId: Value(document.folderId),
            pageCount: Value(document.pageCount),
            fileSizeBytes: Value(document.fileSizeBytes),
            revision: Value(document.revision),
            isFavorite: Value(document.isFavorite),
            isPinned: Value(document.isPinned),
            isDeleted: Value(document.isDeleted),
            deletedAt: Value(document.deletedAt),
            syncState: Value(document.syncState.name),
            isEncryptedLocally: Value(document.isEncryptedLocally),
            remoteBlobId: Value(document.remoteBlobId),
            documentType: Value(document.documentType),
            tagsCsv: Value(document.tagsCsv),
            notes: Value(document.notes),
            contentHash: Value(document.contentHash),
            createdAt: Value(document.createdAt),
            updatedAt: Value(document.updatedAt),
          ),
        );
  }

  @override
  Future<void> saveDocumentWithPages(
    DocumentRecord document,
    List<DocumentPageRecord> pages,
  ) async {
    await _db.transaction(() async {
      await upsertDocument(document);
      for (final page in pages) {
        await _db
            .into(_db.documentPages)
            .insertOnConflictUpdate(
              DocumentPagesCompanion(
                id: Value(page.id),
                documentId: Value(page.documentId),
                pageIndex: Value(page.pageIndex),
                originalFilePath: Value(page.originalFilePath),
                processedFilePath: Value(page.processedFilePath),
                thumbnailFilePath: Value(page.thumbnailFilePath),
                rotationDegrees: Value(page.rotationDegrees),
                filterPreset: Value(page.filterPreset),
                extractedOcrText: Value(page.extractedOcrText),
                isEncrypted: Value(page.isEncrypted),
                createdAt: Value(page.createdAt),
                updatedAt: Value(page.updatedAt),
              ),
            );
      }
    });
  }

  @override
  Future<void> renameDocument(String documentId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    await (_db.update(
      _db.documents,
    )..where((tbl) => tbl.id.equals(documentId))).write(
      DocumentsCompanion(
        title: Value(trimmed),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<void> setFavorite(String documentId, bool isFavorite) async {
    await (_db.update(
      _db.documents,
    )..where((tbl) => tbl.id.equals(documentId))).write(
      DocumentsCompanion(
        isFavorite: Value(isFavorite),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<void> setPinned(String documentId, bool isPinned) async {
    await (_db.update(
      _db.documents,
    )..where((tbl) => tbl.id.equals(documentId))).write(
      DocumentsCompanion(
        isPinned: Value(isPinned),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<void> updateMetadata({
    required String documentId,
    required String tagsCsv,
    String? notes,
  }) async {
    await (_db.update(
      _db.documents,
    )..where((tbl) => tbl.id.equals(documentId))).write(
      DocumentsCompanion(
        tagsCsv: Value(tagsCsv.trim()),
        notes: Value(notes?.trim()),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<void> updatePageProcessing({
    required String pageId,
    required String processedFilePath,
    required String filterPreset,
    required int rotationDegrees,
  }) async {
    await (_db.update(
      _db.documentPages,
    )..where((tbl) => tbl.id.equals(pageId))).write(
      DocumentPagesCompanion(
        processedFilePath: Value(processedFilePath),
        filterPreset: Value(filterPreset),
        rotationDegrees: Value(rotationDegrees),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<void> updatePageOcrText(String pageId, String ocrText) async {
    await (_db.update(
      _db.documentPages,
    )..where((tbl) => tbl.id.equals(pageId))).write(
      DocumentPagesCompanion(
        extractedOcrText: Value(ocrText),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<void> moveToRecycleBin(String documentId, DateTime deletedAt) async {
    await (_db.update(
      _db.documents,
    )..where((tbl) => tbl.id.equals(documentId))).write(
      DocumentsCompanion(
        isDeleted: const Value(true),
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  @override
  Future<void> restoreFromRecycleBin(
    String documentId,
    DateTime restoredAt,
  ) async {
    await (_db.update(
      _db.documents,
    )..where((tbl) => tbl.id.equals(documentId))).write(
      DocumentsCompanion(
        isDeleted: const Value(false),
        deletedAt: const Value(null),
        updatedAt: Value(restoredAt),
      ),
    );
  }

  @override
  Future<void> permanentlyDeleteDocument(String documentId) async {
    await _db.transaction(() async {
      await (_db.delete(
        _db.documentPages,
      )..where((tbl) => tbl.documentId.equals(documentId))).go();
      await (_db.delete(
        _db.documents,
      )..where((tbl) => tbl.id.equals(documentId))).go();
    });
  }

  DocumentRecord _mapDocument(Document row) {
    final parsedSyncState = DocumentSyncState.values.firstWhere(
      (value) => value.name == row.syncState,
      orElse: () => DocumentSyncState.localOnly,
    );

    return DocumentRecord(
      id: row.id,
      title: row.title,
      folderId: row.folderId,
      pageCount: row.pageCount,
      fileSizeBytes: row.fileSizeBytes,
      revision: row.revision,
      isFavorite: row.isFavorite,
      isPinned: row.isPinned,
      isDeleted: row.isDeleted,
      deletedAt: row.deletedAt,
      syncState: parsedSyncState,
      isEncryptedLocally: row.isEncryptedLocally,
      remoteBlobId: row.remoteBlobId,
      documentType: row.documentType,
      tagsCsv: row.tagsCsv,
      notes: row.notes,
      contentHash: row.contentHash,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  DocumentPageRecord _mapPage(DocumentPage row) {
    return DocumentPageRecord(
      id: row.id,
      documentId: row.documentId,
      pageIndex: row.pageIndex,
      originalFilePath: row.originalFilePath,
      processedFilePath: row.processedFilePath,
      thumbnailFilePath: row.thumbnailFilePath,
      rotationDegrees: row.rotationDegrees,
      filterPreset: row.filterPreset,
      extractedOcrText: row.extractedOcrText,
      isEncrypted: row.isEncrypted,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }
}
