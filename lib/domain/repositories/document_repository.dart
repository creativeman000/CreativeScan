import 'package:creative_scan/domain/entities/document_page_record.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/entities/folder_record.dart';

/// Repository contract abstracting local document, page, search, and folder persistence.
abstract interface class DocumentRepository {
  Stream<List<DocumentRecord>> watchRecentDocuments({int limit = 10});
  Stream<List<DocumentRecord>> watchAllDocuments({bool includeDeleted = false});
  Stream<List<DocumentRecord>> watchDeletedDocuments();
  Stream<List<FolderRecord>> watchFolders();
  Future<void> createFolder(FolderRecord folder);
  Future<void> deleteFolder(String folderId);
  Future<void> moveDocumentToFolder(String documentId, String? folderId);
  Future<DocumentRecord?> getDocumentById(String documentId);
  Future<List<DocumentPageRecord>> getPagesForDocument(String documentId);
  Future<List<DocumentRecord>> getDocumentsInFolder(String folderId);
  Future<String?> getFirstThumbnailPath(String documentId);
  Future<List<DocumentRecord>> getFavoriteDocuments();
  Future<List<DocumentRecord>> searchDocuments(String query);
  Future<List<List<DocumentRecord>>> findDuplicateGroups();
  Future<int> getTotalStorageBytes();
  Future<int> countActiveDocuments();
  Future<void> upsertDocument(DocumentRecord document);
  Future<void> saveDocumentWithPages(
    DocumentRecord document,
    List<DocumentPageRecord> pages,
  );
  Future<void> renameDocument(String documentId, String newTitle);
  Future<void> setFavorite(String documentId, bool isFavorite);
  Future<void> setPinned(String documentId, bool isPinned);
  Future<void> updateMetadata({
    required String documentId,
    required String tagsCsv,
    String? notes,
  });
  Future<void> updatePageProcessing({
    required String pageId,
    required String processedFilePath,
    required String filterPreset,
    required int rotationDegrees,
  });
  Future<void> updatePageOcrText(String pageId, String ocrText);
  Future<void> moveToRecycleBin(String documentId, DateTime deletedAt);
  Future<void> restoreFromRecycleBin(String documentId, DateTime restoredAt);
  Future<void> permanentlyDeleteDocument(String documentId);
}
