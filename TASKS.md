# Tasks — Creative Scan

## Stage 1 — Flutter Foundation

- [x] Inspect workspace and installed toolchain (Windows 11)
- [x] Verify stable package versions and licenses on `pub.dev`
- [x] Establish modular Clean Architecture folder structure (`app/`, `core/`, `domain/`, `data/`, `features/`, `assets/`, `test/`, `integration_test/`, `docs/`)
- [x] Configure `pubspec.yaml` and strict `analysis_options.yaml`
- [x] Configure Android identifier (`com.creativescan.app`), disable Auto Backup, exclude sensitive domains via XML rules, and omit `INTERNET` from main manifest
- [x] Configure iOS `Info.plist` display name, privacy flags (`UIFileSharingEnabled=false`, `LSSupportsOpeningDocumentsInPlace=false`), and `AppDelegate.swift`
- [x] Implement Riverpod 3 state management (`ProviderScope`, `ThemePreferenceNotifier`, `PrivacySettingsNotifier`)
- [x] Implement GoRouter 5-tab stateful shell with responsive phone `NavigationBar` and tablet `NavigationRail`
- [x] Implement Material 3 Light, Dark, and AMOLED Black themes with adaptive iOS transitions
- [x] Implement Home, Documents, Scan, Cloud, and Settings screens (zero fake buttons)
- [x] Implement reusable UI components (`SectionHeader`, `StatusBadge`, `AppEmptyState`, `AppLoadingState`, `AppErrorState`, `PrivacyNoticeCard`, `QuickActionTile`)
- [x] Implement privacy-safe logger (`PrivacySafeLogger`) and app-private storage service (`PrivateStorageService`)
- [x] Implement domain entities (`DocumentRecord`, `FolderRecord`, `PrivacySettings`) and `DocumentRepository` contract
- [x] Implement Drift database schema (`Folders`, `Documents`, `DocumentPages`, `AppPreferences`) with privacy-default seeding and `DriftDocumentRepository`
- [x] Write `docs/PRIVACY_SECURITY.md` (threat model, AES-256-GCM design, key lifecycle, recovery design, flagged review items)
- [x] Write Stage 1 documentation (`README.md`, `ARCHITECTURE.md`, `DEVELOPMENT_PLAN.md`, `TASKS.md`, `SETUP.md`, `TESTING.md`, `CHANGELOG.md`, `STAGE_1_REPORT.md`)
- [x] Write Stage 1 unit, database, and widget tests
- [ ] **Blocked (SDK missing):** Install Git + Flutter SDK on this machine (do not auto-install Git per user request)
- [ ] **Blocked (SDK missing):** Generate iOS Xcode project (`ios/Runner.xcodeproj`) & Android Gradle wrapper via `flutter create` (preserving custom files)
- [ ] **Blocked (SDK missing):** Run `flutter pub get` and `dart run build_runner build --delete-conflicting-outputs` (to generate `app_database.g.dart`)
- [ ] **Blocked (SDK missing):** Run `dart format --output=none --set-exit-if-changed .`
- [ ] **Blocked (SDK missing):** Run `flutter analyze`
- [ ] **Blocked (SDK missing):** Run `flutter test`
- [ ] **Blocked (SDK missing):** Run `flutter build apk --debug`

## Smart Scanner Engine (v2.1.0+4)

- [x] Modular `lib/features/scanner/` architecture (`domain/`, `camera/`, `detection/`, `tracking/`, `quality/`, `capture/`, `perspective/`, `batch_scanning/`, `presentation/`)
- [x] Dual-strategy `SmartDocumentDetector` (Otsu paper + dark-on-light fallback) & scene signature duplicate hash
- [x] `CornerTracker` (EMA smoothing, miss-frame hysteresis, outlier rejection)
- [x] `CaptureQualityAnalyzer` (blur, exposure, glare, size, corners, single guidance message)
- [x] `AutoCaptureController` 8-state machine with 950ms stability window & duplicate guard
- [x] `PerspectiveCorrector` true inverse 3x3 planar homography with bilinear sampling
- [x] `CameraCoordinateMapper` (`BoxFit.cover`, sensor rotation, mirroring, `computeContainRect`)
- [x] Color-coded overlay (Blue/Orange/Green), circular shutter progress ring, haptics, `ScanSessionRepository`
- [x] Upgraded `ScanEditorScreen` (exact image-mapped handles, active corner badge, Before/After compare, Full image, Rotate/Flip, 8 filters, Brightness/Contrast/Saturation/Shadow/Whiten, Text Note, OCR)
- [x] Automated CV, homography, mapping, tracking, quality, and FSM tests (`test/scanner/smart_scanner_engine_test.dart`)
- [x] `docs/SCANNER_ENGINE_REPORT.md`
- [ ] iOS physical device testing & verification (requires macOS + Xcode)

## Next Stage (Do Not Start Until Stage 1 Is Verified)

- [ ] Stage 2: Premium UI & navigation polish + persistent theme selection in Drift
