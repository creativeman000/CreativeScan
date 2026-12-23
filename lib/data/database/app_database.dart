import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'package:creative_scan/core/constants/app_constants.dart';
import 'package:creative_scan/data/database/tables.dart';

part 'app_database.g.dart';

/// Main Drift SQLite database for Creative Scan.
///
/// Run `dart run build_runner build --delete-conflicting-outputs` to generate
/// `app_database.g.dart` whenever tables or schemaVersion change.
@DriftDatabase(tables: [Folders, Documents, DocumentPages, AppPreferences])
class AppDatabase extends _$AppDatabase {
  /// Production constructor using `drift_flutter` platform defaults inside
  /// app-private storage.
  AppDatabase.defaults()
    : super(driftDatabase(name: AppConstants.databaseFileName));

  /// Constructor for unit tests (e.g. `NativeDatabase.memory()`).
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
      await _seedPrivacyDefaults();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      // Non-destructive v1 -> v2 upgrade preserving all existing user data.
      if (from < 2) {
        await m.addColumn(documents, documents.isPinned);
        await m.addColumn(documents, documents.documentType);
        await m.addColumn(documents, documents.tagsCsv);
        await m.addColumn(documents, documents.notes);
        await m.addColumn(documents, documents.contentHash);
      }
    },
    beforeOpen: (OpeningDetails details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // Improve cold-start & concurrent read responsiveness on mobile flash storage.
      await customStatement('PRAGMA journal_mode = WAL');
      await customStatement('PRAGMA synchronous = NORMAL');
      await customStatement('PRAGMA temp_store = MEMORY');
      await customStatement('PRAGMA cache_size = -8000');
    },
  );

  /// Ensures privacy-first preferences exist from first launch.
  Future<void> _seedPrivacyDefaults() async {
    final now = DateTime.now().toUtc();
    final defaults = <String, String>{
      'cloud_backup_enabled': 'false',
      'recovery_key_verified': 'false',
      'wifi_only_uploads': 'true',
      'biometric_app_lock_enabled': 'false',
      'theme_preference': 'system',
    };

    for (final entry in defaults.entries) {
      await into(appPreferences).insertOnConflictUpdate(
        AppPreferencesCompanion.insert(
          key: entry.key,
          value: entry.value,
          updatedAt: now,
        ),
      );
    }
  }

  /// Reads a non-secret preference value by key.
  Future<String?> getPreference(String key) async {
    final query = select(appPreferences)..where((tbl) => tbl.key.equals(key));
    final row = await query.getSingleOrNull();
    return row?.value;
  }

  /// Writes a non-secret preference value.
  Future<void> setPreference(String key, String value) async {
    await into(appPreferences).insertOnConflictUpdate(
      AppPreferencesCompanion.insert(
        key: key,
        value: value,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }
}
