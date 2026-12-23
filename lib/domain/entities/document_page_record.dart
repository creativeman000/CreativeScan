/// Domain representation of a single page stored in app-private storage.
class DocumentPageRecord {
  const DocumentPageRecord({
    required this.id,
    required this.documentId,
    required this.pageIndex,
    required this.originalFilePath,
    required this.createdAt,
    required this.updatedAt,
    this.processedFilePath,
    this.thumbnailFilePath,
    this.rotationDegrees = 0,
    this.filterPreset = 'original',
    this.extractedOcrText,
    this.isEncrypted = false,
  });

  final String id;
  final String documentId;
  final int pageIndex;
  final String originalFilePath;
  final String? processedFilePath;
  final String? thumbnailFilePath;
  final int rotationDegrees;
  final String filterPreset;
  final String? extractedOcrText;
  final bool isEncrypted;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get displayImagePath => processedFilePath ?? originalFilePath;
  bool get isPdf => originalFilePath.toLowerCase().endsWith('.pdf');
}
