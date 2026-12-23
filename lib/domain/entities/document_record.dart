/// Cloud backup synchronization state for a document.
enum DocumentSyncState {
  localOnly,
  pendingEncryptedUpload,
  syncedEncrypted,
  conflictDetected,
  uploadFailed,
  notConfigured,
}

/// Core immutable document metadata entity used across the domain and UI layers.
class DocumentRecord {
  const DocumentRecord({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.fileSizeBytes,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.folderId,
    this.isFavorite = false,
    this.isPinned = false,
    this.isDeleted = false,
    this.deletedAt,
    this.syncState = DocumentSyncState.localOnly,
    this.isEncryptedLocally = false,
    this.remoteBlobId,
    this.documentType = 'document',
    this.tagsCsv = '',
    this.notes,
    this.contentHash,
  });

  final String id;
  final String title;
  final String? folderId;
  final int pageCount;
  final int fileSizeBytes;
  final int revision;
  final bool isFavorite;
  final bool isPinned;
  final bool isDeleted;
  final DateTime? deletedAt;
  final DocumentSyncState syncState;
  final bool isEncryptedLocally;
  final String? remoteBlobId;
  final String documentType;
  final String tagsCsv;
  final String? notes;
  final String? contentHash;
  final DateTime createdAt;
  final DateTime updatedAt;

  List<String> get tags => tagsCsv
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
}
