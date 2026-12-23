import 'package:drift/drift.dart';

/// Local folder metadata.
class Folders extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 120)();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Core scanned document metadata.
///
/// Designed for offline-first use with explicit revision tracking, conflict
/// safety, recycle bin soft-deletes, and opaque cloud blob IDs so filenames
/// never leak document titles to Google Drive.
class Documents extends Table {
  TextColumn get id => text()();
  TextColumn get title => text().withLength(min: 1, max: 200)();
  TextColumn get folderId => text().nullable().references(Folders, #id)();
  IntColumn get pageCount => integer().withDefault(const Constant(0))();
  IntColumn get fileSizeBytes => integer().withDefault(const Constant(0))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  // Stored as enum name (`localOnly`, `syncedEncrypted`, `conflictDetected`, etc.)
  TextColumn get syncState => text().withDefault(const Constant('localOnly'))();

  // Whether page blobs & sensitive metadata are currently encrypted at rest.
  BoolColumn get isEncryptedLocally =>
      boolean().withDefault(const Constant(false))();

  // Opaque random UUID/ID used on Google Drive instead of document title.
  TextColumn get remoteBlobId => text().nullable()();
  IntColumn get remoteRevision => integer().nullable()();

  // --- Added in schemaVersion 2 (Creative Scan 3.0) ---
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();
  TextColumn get documentType =>
      text().withDefault(const Constant('document'))();
  TextColumn get tagsCsv => text().withDefault(const Constant(''))();
  TextColumn get notes => text().nullable()();
  // SHA-256 fingerprint of raw document bytes for real duplicate detection.
  TextColumn get contentHash => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Individual pages belonging to a document.
///
/// Original image paths stay isolated in app-private storage so edits are
/// always reversible. Sensitive fields will be encrypted in Stage 15.
class DocumentPages extends Table {
  TextColumn get id => text()();
  TextColumn get documentId => text().references(Documents, #id)();
  IntColumn get pageIndex => integer()();
  TextColumn get originalFilePath => text()();
  TextColumn get processedFilePath => text().nullable()();
  TextColumn get thumbnailFilePath => text().nullable()();
  IntColumn get rotationDegrees => integer().withDefault(const Constant(0))();
  TextColumn get filterPreset =>
      text().withDefault(const Constant('original'))();
  TextColumn get extractedOcrText => text().nullable()();
  BoolColumn get isEncrypted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Non-secret key/value application preferences (theme, privacy flags, etc.).
///
/// Encryption keys, recovery keys, passwords, and OAuth tokens must NEVER be
/// stored in this table — they belong exclusively in Android Keystore /
/// iOS Keychain via platform secure storage.
class AppPreferences extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}
