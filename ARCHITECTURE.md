# Architecture — Creative Scan

## Architectural Style

Creative Scan uses **Clean Architecture** combined with a feature-first folder layout, **Riverpod 3** (`Notifier` / `NotifierProvider`), **GoRouter** (`StatefulShellRoute.indexedStack`), and **Drift** (reactive SQLite).

```text
lib/
  main.dart
  app/
    app.dart                    # Root MaterialApp.router + Light/Dark/AMOLED theme wiring
    router/
      app_routes.dart           # Named route constants
      app_router.dart           # GoRouter 5-branch stateful shell (debug logging off)
      app_shell.dart            # Responsive phone NavigationBar / tablet NavigationRail
    theme/
      app_tokens.dart           # Spacing, radii, blue/white/dark/AMOLED color tokens
      app_theme.dart            # Material 3 ThemeData with adaptive iOS transitions
      theme_controller.dart     # Riverpod 3 ThemePreferenceNotifier
  core/
    constants/app_constants.dart
    errors/app_failure.dart     # Sealed privacy-safe failure hierarchy
    services/
      privacy_safe_logger.dart  # Debug-only logger with defensive secret redaction
      private_storage_service.dart # App-private directories & temp cleanup
    utilities/format_utils.dart
    widgets/                    # Reusable rounded UI components & state views
  domain/
    entities/                   # DocumentRecord, FolderRecord, PrivacySettings
    repositories/               # Abstract DocumentRepository contract
  data/
    database/
      tables.dart               # Folders, Documents, DocumentPages, AppPreferences
      app_database.dart         # Drift @DriftDatabase + privacy-default seeding
      database_providers.dart   # Riverpod providers + PrivacySettingsNotifier
    repositories/
      drift_document_repository.dart
  features/
    home/                       # Stage 1 implemented
    document_library/           # Stage 1 foundation (full CRUD in Stage 8)
    scanner/                    # Smart Scanner Engine (camera, detection, tracking, quality, capture, perspective, batch)
    cloud/                      # E2EE Google Drive disclosure & Recovery Key flow
    settings/                   # Stage 1 implemented
    crop_editor/                # Reserved (Stage 5)
    image_enhancement/          # Reserved (Stage 6)
    document_editor/            # Reserved (Stage 7)
    ocr/                        # Reserved (Stage 10)
    export/                     # Reserved (Stages 9 & 11)
    ai_tools/                   # Reserved (Stage 14 — optional & consent-gated)
```

## Privacy-First Architectural Invariants

1. **No network before consent:** Release/main Android manifest has zero `INTERNET` permission in Stage 1. Cloud services are abstracted and strictly gated behind `PrivacySettings.canEnableCloudBackup` (requires verified recovery key + explicit opt-in).
2. **Opaque cloud identifiers:** `Documents.remoteBlobId` holds a random opaque ID so sensitive document titles are never sent as Google Drive filenames.
3. **Revision & conflict safety:** `Documents.revision`, `Documents.remoteRevision`, and `DocumentSyncState.conflictDetected` prevent silent overwrites during future sync.
4. **Reversible edits:** `DocumentPages.originalFilePath` is separated from `processedFilePath` so image enhancement and cropping remain non-destructive.
5. **No secrets in SQLite preferences:** `AppPreferences` stores only non-secret UI/privacy flags. Cryptographic keys, recovery keys, and OAuth tokens belong exclusively in Android Keystore / iOS Keychain (Stage 12/15).
6. **Budget Android performance:** Zero heavy native dependencies in Stage 1; future image processing, OCR, and encryption will run in background isolates with bounded concurrency and streaming uploads.

## Platform Adaptation

- **Android:** Material 3 with predictive back page transitions, `minSdk = 24`, `targetSdk = 36`, `compileSdk = 36`, `applicationId = com.creativescan.app`, `allowBackup="false"`, and XML backup exclusion rules.
- **iOS:** Cupertino icons inside adaptive shell chrome, `CupertinoPageTransitionsBuilder`, `UIFileSharingEnabled = false`, `LSSupportsOpeningDocumentsInPlace = false`, no tracking declarations. Xcode project generation and iOS compilation require macOS.

## Stage 1 Verified Dependencies

All versions and licenses were checked against `pub.dev`:

| Package | Constraint | License | Role |
| :--- | :--- | :--- | :--- |
| `flutter_riverpod` | `^3.5.0` | MIT | State management & DI (`NotifierProvider`) |
| `go_router` | `^18.2.1` | BSD-3-Clause | Declarative 5-tab navigation shell |
| `drift` | `^2.35.4` | MIT | Offline-first SQLite ORM & reactive streams |
| `drift_flutter` | `^0.3.0` | MIT | Platform database setup (`sqlite3_flutter_libs` omitted as deprecated on `sqlite3` 3.x) |
| `path_provider` | `^2.1.5` | BSD-3-Clause | App-private storage directories |
| `uuid` | `^4.7.0` | MIT | Unique IDs for offline-first docs & opaque blob IDs |
| `intl` | `^0.20.2` | BSD-3-Clause | Locale-aware date/number formatting |
| `flutter_lints` (dev) | `^6.0.0` | BSD-3-Clause | Static analysis rules |
| `drift_dev` (dev) | `^2.35.3` | MIT | Drift code generation |
| `build_runner` (dev) | `^2.17.2` | BSD-3-Clause | Code generator runner |

Planned for Stages 12 & 15 (not added yet):
- `cryptography` (`^2.9.0`, Apache-2.0) — AES-256-GCM authenticated encryption
- `flutter_secure_storage` (`^10.3.1`, BSD-3-Clause) — Android Keystore / iOS Keychain wrapping
