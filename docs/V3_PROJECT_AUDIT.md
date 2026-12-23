# Creative Scan 3.0 — Project Audit

**Audit Date:** 2026-12-20  
**Audited Version:** `2.1.0+4`  
**Target Release:** `3.0.0+5`  
**Connected Test Device:** Samsung Galaxy M12 (`SM_M127G`, Android, `RZ8T10QC37X`)

---

## 1. Verified Existing Functionality (Working Today)

- **Clean Architecture & Riverpod 3:** Clean separation under `lib/app/`, `lib/core/`, `lib/domain/`, `lib/data/`, `lib/features/`.
- **Smart Scanner Engine (v2.1):** Dual-strategy `SmartDocumentDetector` (`otsu_paper` + `dark_on_light_fallback`), `CornerTracker` (EMA smoothing, hysteresis, outlier rejection), `CaptureQualityAnalyzer`, 8-state `AutoCaptureController` with duplicate-page scene guard, true inverse 3×3 homography `PerspectiveCorrector`, `CameraCoordinateMapper`, live `CameraPreview`, hardware flash (`Off / Auto / Torch / On`), camera switch, multi-page batch session (`ScanSessionRepository`).
- **Crop & Scan Editor:** Image-mapped draggable 4-corner handles (`computeContainRect`), active corner badge, Before/After compare, Full image, Rotate Left/Right, Flip, 8 enhancement filters, Brightness/Contrast/Saturation/Shadow Fix/Whiten Page, stamped Text Note, Offline OCR.
- **Document Library & Folders:** Drift SQLite (`Folders`, `Documents`, `DocumentPages`, `AppPreferences`), live thumbnails, favorites, folder creation, move-to-folder, **Export Folder as PDF**, Recycle Bin soft delete/restore/permanent delete.
- **E2EE Security Core:** `E2eeCryptoService` (AES-256-GCM, `CSB1` authenticated envelope, AAD binding, HKDF-SHA256, unique 96-bit nonces), `RecoveryKeyService` (256-bit Base32 + SHA-256 fingerprint), `FlutterSecureKeyStore` (Keystore/Keychain), `EncryptedCloudBackupService` + `MockCloudDriveClient`.
- **Android Build & Tests:** `40 / 40` unit/CV/E2EE/export/DB/widget tests passing; `flutter analyze --no-fatal-infos` shows **0 errors, 0 warnings** (27 info notices for Flutter 3.47+ `material.dart → material_ui.dart` migration).

---

## 2. Gaps & Incomplete Functionality Found

| Area | Finding | Risk | V3 Resolution |
| :--- | :--- | :--- | :--- |
| Navigation | Bottom bar uses `Cloud` instead of v3 `Tools` hub | Medium | Switch primary tabs to `Home / Documents / Scan / Tools / Settings`; keep `Cloud` directly accessible from Tools, Home & Settings |
| Database schema | `schemaVersion == 1` lacks `isPinned`, `documentType`, `tagsCsv`, `notes`, `contentHash` | Medium | Add safe versioned migration `v1 → v2` with regression test preserving existing data |
| Search | Documents filter searches `title` only (ignores OCR text, tags, notes) | High | Add full offline search across title, tags, notes, and `DocumentPages.extractedOcrText` |
| Persistence | Theme, Wi-Fi-only, and biometric toggle held in memory on restart | Medium | Hydrate & persist non-secret preferences via Drift `AppPreferences` |
| PDF Toolkit | No dedicated Merge, Compress (before/after size), Watermark, or Template PDF UI | High | Build real offline `PdfToolkitService` + `ToolsScreen` |
| Advanced modes | Receipt, ID Card, Business Card modes share camera UI without dedicated parsing/layout workflows | High | Add real ID Card Front+Back combiner, Receipt field parser (with uncertainty notes + CSV), Business Card parser, and visual Signature Pad |
| App Security | Biometric lock exists; no PIN lock fallback; no duplicate-document fingerprint check | Medium | Add salted-hash `PinLockService` in `FlutterSecureKeyStore` + SHA-256 `contentHash` duplicate finder |
| Google Drive OAuth | Real OAuth client credentials not provisioned in repo | High (honest limit) | Keep backup safely locked off with mock-tested E2EE core; document exact OAuth setup in `docs/CLOUD_SYNC_REPORT.md` |
| Export formats | `ExportCenterScreen` enables PDF/JPG/PNG; other formats show `Soon` | Low (intentional per v2 request) | Keep PDF/JPG/PNG live in Export Center and document exact status of all 14 formats in `docs/EXPORT_ENGINE_REPORT.md` |
| iOS verification | Built on Windows 11 host (no macOS/Xcode) | Medium | Keep iOS source compatible; clearly mark iOS builds/XCTest pending macOS |

---

## 3. Architectural & Security Weaknesses

1. **No local file encryption at rest yet for saved raw images/SQLite OCR text** — `isEncryptedLocally` column exists and cloud backup envelopes are AES-256-GCM encrypted, but local files in app-private storage remain plaintext on disk until full local-encryption key unlocking UX is rolled out. Must remain honestly disclosed in UI and `SECURITY.md`.
2. **Release signing:** `android/app/build.gradle.kts` still points `release` builds to `debug` signing config for local sideload testing. Real Play Store releases require `android/key.properties` outside VCS.
3. **Deprecation cleanup:** Flutter 3.50.3 flags `package:flutter/material.dart` imports as deprecated info notices (non-fatal). Migration deferred to avoid churn across 25+ files during v3 feature delivery.

---

## 4. V3.0 Implementation Plan

1. **Phase 1 — Foundation & DB v2 Migration:** Upgrade Drift `schemaVersion` `1 → 2` (non-destructive), add `isPinned`, `documentType`, `tagsCsv`, `notes`, `contentHash`, add real OCR/tag/note local search, and persist preferences.
2. **Phase 2 — Navigation & Tools Hub:** Update shell to `Home / Documents / Scan / Tools / Settings`; build professional `ToolsScreen`.
3. **Phase 3 — Real PDF Toolkit & Document Tools:** Implement Merge PDF, Compress PDF (with before/after size), Watermark PDF, Blank/Template PDF, ID Card Front+Back combiner, Receipt Parser (+ CSV export), Business Card Parser, Visual Signature Pad, and SHA-256 Duplicate Finder.
4. **Phase 4 — Security & Metadata:** Add salted-SHA-256 `PinLockService` in Keystore/Keychain; add Pin, Tags & Notes editing on `DocumentPreviewScreen`.
5. **Phase 5 — QA, Docs & Release Artifacts:** Write migration, search, PDF toolkit, parser, duplicate, and PIN lock tests; run `build_runner`, `flutter analyze`, `flutter test`; build `CreativeScan.apk` (`3.0.0+5` release), debug APK, and AAB; install & verify live on Samsung Galaxy M12; produce full v3 documentation suite.
