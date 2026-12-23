# Changelog

All notable changes to Creative Scan are documented in this file.

## [4.0.0] - 2026-12-23 — Universal Scanner Engine, Performance & Open-Source Release

### Added
- **Universal Free-Format Detection Engine** (`lib/features/scanner/domain/detection_config.dart`, `detection/preprocessing.dart`, `detection/edge_detection.dart`, `detection/contour_extractor.dart`, upgraded `detection/document_detector.dart`).
  - Removed hardcoded A4 / aspect-ratio rejection (`0.34..2.4` and `0.42..2.15`) and `0.45` frame-area bias.
  - Added 4 independent strategies: `otsu_paper`, `dark_on_light_fallback`, `adaptive_shadow` (integral-image illumination normalization), and `sobel_canny` (NMS + hysteresis + enclosed fill).
  - Added pure-Dart convex hull + closed-loop `approxPolyDP` 4-corner fitting, subpixel Sobel corner refinement, tilted-normal edge checks, and IoU deduplication.
- **Persistent Background Isolate (`ScannerWorker`)** (`lib/features/scanner/processing/scanner_worker.dart`) replacing synchronous UI-thread live camera detection.
- **Free-Format Geometry & Hardened Homography** (`perspective_corrector.dart`): `W = max(dist(TL,TR), dist(BL,BR))`, `H = max(dist(TL,BL), dist(TR,BR))`, optional decoupled output presets (`Free`, `A4`, `A3`, `A5`, `Letter`, `Legal`), proportional `4800 px` cap, determinant/pivot stability checks, border fill, and `img.bakeOrientation`.
- **Upgraded Corner Tracking & 5-Space Coordinate Mapping**: clockwise polar-angle ordering, `StabilityAnalyzer`, manual override lock, wired `mapPreviewBoundaryToStillImage`, fixed `fullFrame` 5% clipping fallback bug, and a 2.4× zoomed `_CornerMagnifierLoupe`.
- **Native Read-Only PDF Rendering Bridge**: `NativePdfRenderer`, Android `PdfRendererChannel.kt`, iOS `PDFKit` handler in `AppDelegate.swift`, and streaming SHA-256 + real page count on PDF import.
- **Launch Speed & Smoothness Optimizations**:
  - `PaintingBinding.instance.imageCache` tuned to `36 MiB` / 80 entries for budget devices.
  - SQLite `WAL`, `synchronous = NORMAL`, `temp_store = MEMORY`, and `cache_size = -8000` in `AppDatabase.beforeOpen`.
  - Removed synchronous `File.existsSync()` calls inside `build()` on Home and Documents screens; added `cacheWidth`, `gaplessPlayback`, `filterQuality: FilterQuality.low`, `RepaintBoundary`, and `cacheExtent`.
  - Deferred recursive `storageUsageProvider` scan off the initial frame.
  - Trimmed `SplashScreen` delay (`900 ms → 350 ms`).
  - Enabled explicit R8 minification & resource shrinking (`isMinifyEnabled = true`, `isShrinkResources = true`) and optional `android/key.properties` release signing.
- **iOS Privacy Usage Descriptions** added to `ios/Runner/Info.plist` (`NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSFaceIDUsageDescription`).
- **Open-Source GitHub Suite**: `LICENSE` (MIT), `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `android/key.properties.example`, `.github/ISSUE_TEMPLATE/`, `.github/PULL_REQUEST_TEMPLATE.md`, `.github/workflows/flutter_ci.yml`, and `docs/V4_P1_BENCHMARK_REPORT.md`.

### Removed
- Removed duplicate legacy Otsu paper detector inside `ImageProcessingService` (delegated cleanly to `SmartDocumentDetector`).

### Verified
- Synthetic 19-scene V3 vs V4 benchmark: Recall `56.3% (9/16) → 100.0% (16/16)`, FPR `0.0%`, mean corner error `0.0151 → 0.0130`, avg CPU latency `5.26 ms` (off UI thread).
- `flutter analyze --no-fatal-infos`: 0 errors, 0 warnings.
- `flutter test`: `55 / 55` passed.
- `flutter build apk --release`: `CreativeScan.apk` (`101.0 MB`, `4.0.0+6`, R8 + resource shrinking + 99.0% MaterialIcons tree-shaking).
- Measured on Samsung Galaxy M12 (`SM_M127G`): cold start `WaitTime` dropped from `10162 ms` (`Status: timeout`, debug build) to `3051 ms` (`Status: ok`, release build, PID `7590`).
- Zero new `pubspec.yaml` dependencies added.

## [3.0.0] - 2026-12-20 — Creative Scan 3.0 Product Upgrade

### Added
- Non-destructive Drift `schemaVersion` `1 → 2` migration (`isPinned`, `documentType`, `tagsCsv`, `notes`, SHA-256 `contentHash`).
- Upgraded 5-tab navigation (**Home · Documents · Scan · Tools · Settings**) with **Tools** hub (`ToolsScreen`).
- `PdfToolkitService` (Compress PDF with before/after sizes, Template PDFs, ID Card Front & Back A4 PDF, Watermark PDF, `%PDF-` validation).
- `StructuredFieldParser` (Receipt parser with uncertainty warnings + CSV share, Business Card parser) integrated in `OcrScreen`.
- `SignaturePadScreen` (finger/stylus visual PNG signature saved locally).
- Offline local search across title, tags, notes, and extracted OCR text + SHA-256 duplicate finder.
- `PinLockService` (salted SHA-256 PIN stored in Android Keystore / iOS Keychain).
- Full v3 documentation suite (`docs/V3_PROJECT_AUDIT.md`, `SECURITY.md`, `PRIVACY.md`, `docs/EXPORT_ENGINE_REPORT.md`, `docs/CLOUD_SYNC_REPORT.md`, `docs/V3_RELEASE_NOTES.md`, `docs/V3_IMPLEMENTATION_REPORT.md`).

### Verified
- `46 / 46` tests passing, 0 analyzer errors/warnings, `CreativeScan.apk` (`100.63 MB`) installed & running on Samsung Galaxy M12 (`PID 10030`).

## [1.0.0] - 2026-12-19 — Design Tokens, Unique App Logo, E2EE Vault & Modular Engines

### Added
- Unique **Creative Scan** cobalt/white/teal app icon, Stitch `DESIGN.md` tokens, Splash & Onboarding screens.
- Real E2EE vault (`cryptography` AES-256-GCM `CSB1`, unique 96-bit nonces, AAD binding, HKDF-SHA256), `RecoveryKeyService`, `FlutterSecureKeyStore`, `BiometricLockService`, `EncryptedCloudBackupService`.
- Isolate-backed `ImageProcessingService`, `DocumentEditorHistory`, `MlKitOnDeviceOcrEngine` (EN/HI/MR), and modular `DocumentExportService`.

## [0.1.0] - 2026-12-19 — Stage 1 Foundation (Privacy-First)

### Added
- Clean Architecture scaffold, Drift schema v1, Material 3 Light/Dark/AMOLED themes, GoRouter 5-tab shell, privacy utilities, and initial tests & documentation.
