# Creative Scan V4 — P1 Universal Scanner Engine Report

**Branch:** `feature/creative-scan-v4-p1`  
**Baseline Commit:** V3.0.0+5 (`master`)  
**Date:** 2026-12-23  
**Platform:** Windows 11 (Flutter `3.50.3` / Dart `3.14.3`) · Connected device: Samsung Galaxy M12 (`SM_M127G`, `RZ8T10QC37X`)

---

## 1. Summary of P1 Upgrades

1. **Universal Free-Format Detection (`SmartDocumentDetector`)**
   - Removed hardcoded aspect-ratio rejection (`0.34..2.4` in V3 `SmartDocumentDetector`, `0.42..2.15` in duplicate V3 `ImageProcessingService` detector).
   - Eliminated duplicate detector code by delegating `ImageProcessingService.detectPaperQuadInGrayGrid` / `detectQuadFromLumaPlane` directly to `SmartDocumentDetector`.
   - Removed the `0.45` frame-area bias; introduced a flat plateau scoring curve (`0.08..0.85`).
   - Added 4 independently configurable strategies: `otsu_paper`, `dark_on_light_fallback`, `adaptive_shadow` (integral-image illumination normalization + adaptive threshold), and `sobel_canny` (Sobel → NMS → hysteresis → enclosed region fill).
   - Added pure-Dart convex hull + closed-loop Ramer-Douglas-Peucker (`approxPolyDP`) 4-corner fitting + subpixel Sobel-weighted corner refinement.
   - Sampled edge continuity orthogonally along **tilted edge normals** instead of fixed axis-aligned `(±1, 0)` / `(0, ±1)` probes.
   - Added IoU duplicate-candidate suppression and confidence-gated fallback to manual crop.

2. **Free-Format Geometry & Validated Homography**
   - Added `DetectionMode` (`autoDetect`, `freeFormat`, `a4`, `a3`, `a5`, `letter`, `legal`, `manualCrop`, `fullImage`) — strictly decoupling detection from optional output formatting.
   - Implemented `DocumentOutputDimensions.fromBoundary` using `W = max(dist(TL,TR), dist(BL,BR))`, `H = max(dist(TL,BL), dist(TR,BR))`.
   - Raised default proportional max-edge cap from `3200 px` to `4800 px` (scales proportionally without distorting aspect ratio).
   - Added matrix pivot-ratio condition check (`maxPivot / minPivot > 1e11`), determinant check (`|det| > 1e-7`), explicit out-of-bounds border fill, and `img.bakeOrientation`.

3. **Corner Ordering, Tracking & Camera Coordinate Mapping**
   - Upgraded `DocumentBoundary.orderCorners` to centroid polar-angle clockwise ordering (`orderCornersClockwise`) preventing vertex collisions on `~45°` rotated quads.
   - Added `hasDistinctCorners`, `minEdgeLength`, `isSelfIntersecting`, `aspectRatio`, and `boundingBoxIou`.
   - Upgraded `CornerTracker` with `StabilityAnalyzer`, adaptive EMA alpha, edge-snapping, temporal confidence, and manual override lock.
   - Expanded `CameraCoordinateMapper` across all 5 coordinate spaces (sensor → preview → viewport → still image → crop editor) and wired `mapPreviewBoundaryToStillImage` from `ScannerScreen` into `ScanEditorScreen`.
   - Fixed the V3 `ScanEditorScreen._runAutoDetect()` bug that clipped 5% off every edge when detection fell back to `fullFrame`.
   - Replaced the coordinate-only badge while dragging handles with a real **2.4× zoomed `_CornerMagnifierLoupe`** plus an optional output preset strip (`Free`, `A4`, `A3`, `A5`, `Letter`, `Legal`).

4. **Persistent Background Isolate (`ScannerWorker`)**
   - Replaced synchronous UI-thread live frame processing in `ScannerScreen._onCameraFrame` with a single long-lived background `Isolate` (`CreativeScan.ScannerWorker`).
   - Supports generation-based stale-frame dropping, cancellation (`cancelPendingLiveFrames`), full-res still detection, perspective warp, error propagation, and clean disposal.
   - Zero per-frame isolate spawning.

5. **Native PDF Rendering Bridge (Read-Only)**
   - Added `PdfPageRenderer` / `NativePdfRenderer` (`com.creativescan.app/pdf_renderer`).
   - Android: `PdfRendererChannel.kt` using `android.graphics.pdf.PdfRenderer` with `MODE_READ_ONLY` `ParcelFileDescriptor`, background single-thread executor, resolution-aware scaling, and guaranteed resource disposal.
   - iOS: `PDFKit` (`PDFDocument`) implementation inside `ios/Runner/AppDelegate.swift` running on a dedicated `DispatchQueue` with `autoreleasepool`.
   - Wired `DocumentImportService.importPdfFile()` to query real PDF page counts and compute **streaming SHA-256** (`openRead()`) without loading entire PDFs into RAM or modifying original PDF bytes.

---

## 2. V3 vs V4 Benchmark Results (19 Labelled Synthetic Scenes)

Executed via `flutter test test/scanner/v4_universal_benchmark_test.dart --reporter expanded`:

| Scenario | V3 Legacy Detector | V4 Universal Detector | Winning Strategy |
| --- | :---: | :---: | --- |
| A4 portrait white | HIT | HIT | `otsu_paper` |
| A3 large sheet (~88% area) | **MISS** | **HIT** | `otsu_paper` |
| A5 medium sheet | HIT | HIT | `adaptive_shadow` |
| Long narrow receipt (aspect ~0.24) | **MISS** | **HIT** | `adaptive_shadow` |
| Ultra-narrow receipt (aspect ~0.19) | **MISS** | **HIT** | `adaptive_shadow` |
| Wide custom banner/card (aspect ~3.3) | **MISS** | **HIT** | `adaptive_shadow` |
| Broadsheet newspaper (~86% textured) | **MISS** | **HIT** | `otsu_paper` |
| Notebook ruled page | HIT | HIT | `sobel_canny` |
| Certificate landscape | HIT | HIT | `sobel_canny` |
| Small visiting card (~7.5% area) | **MISS** | **HIT** | `adaptive_shadow` |
| Dark ID card on light table | HIT | HIT | `dark_on_light_fallback` |
| Rotated ~30° document | HIT | HIT | `adaptive_shadow` |
| Perspective trapezoid | HIT | HIT | `otsu_paper` |
| Uneven shadow gradient | HIT | HIT | `otsu_paper` |
| Low-light dim paper | **MISS** | **HIT** | `otsu_paper` |
| Multiple rectangles (pick main doc) | HIT | HIT | `otsu_paper` |
| NEG: blank wall | MISS (TN) | MISS (TN) | — |
| NEG: random noise clutter | MISS (TN) | MISS (TN) | — |
| NEG: irregular L-shape | MISS (TN) | MISS (TN) | — |

| Metric | V3 Legacy | V4 P1 | Delta |
| --- | ---: | ---: | ---: |
| Recall (True Positive Rate) | **56.3%** (9/16) | **100.0%** (16/16) | **+43.7 pp** |
| False-Negative Rate (FNR) | 43.8% | **0.0%** | -43.8 pp |
| False-Positive Rate (FPR) | 0.0% (0/3) | 0.0% (0/3) | 0.0 pp |
| Mean Corner Localization Error | 0.0151 | **0.0130** | **-13.9%** |
| Avg Detection Latency (CPU, 72×96) | 2.21 ms | **5.26 ms** (background isolate) | +3.05 ms (off UI thread) |

> **Honest Scope Note:** These numbers come from a deterministic synthetic dataset covering geometry, scale, aspect ratios, shadows, and dim lighting. Real-world camera accuracy across textured wood desks, glass glare, folded papers, and hand occlusions will be lower and should be measured on physical photographs during field QA.

---

## 3. Dependency Changes

- **Zero new `pubspec.yaml` dependencies added** (pure Dart computer vision, zero OpenCV bloat, zero native third-party PDF libs).
- All existing V3 packages, SQLite schema (`v2`), AES-256-GCM (`CSB1`), HKDF-SHA256, digital signatures, OCR (`google_mlkit_text_recognition`), PDF generation (`package:pdf`), and Google Drive (`CloudDriveClient`) abstractions remain unchanged.

---

## 4. Changed-File Inventory

**Added:**
- `lib/features/scanner/domain/detection_config.dart`
- `lib/features/scanner/detection/preprocessing.dart`
- `lib/features/scanner/detection/edge_detection.dart`
- `lib/features/scanner/detection/contour_extractor.dart`
- `lib/features/scanner/processing/scanner_worker.dart`
- `lib/features/scanner/data/native_pdf_renderer.dart`
- `android/app/src/main/kotlin/com/creativescan/app/PdfRendererChannel.kt`
- `test/scanner/v4_universal_benchmark_test.dart`
- `docs/V4_P1_BENCHMARK_REPORT.md`

**Modified:**
- `lib/features/scanner/domain/scanner_models.dart`
- `lib/features/scanner/detection/document_detector.dart`
- `lib/features/scanner/tracking/corner_tracker.dart`
- `lib/features/scanner/perspective/perspective_corrector.dart`
- `lib/features/scanner/camera/camera_coordinate_mapper.dart`
- `lib/features/scanner/quality/capture_quality_analyzer.dart`
- `lib/features/scanner/data/document_import_service.dart`
- `lib/features/scanner/presentation/scanner_screen.dart`
- `lib/features/crop_editor/presentation/scan_editor_screen.dart`
- `lib/features/image_enhancement/data/image_processing_service.dart`
- `android/app/src/main/kotlin/com/creativescan/app/MainActivity.kt`
- `ios/Runner/AppDelegate.swift`
- Formatter-only updates: `enhancement_options.dart`, `scan_session_repository.dart`, `auto_capture_controller.dart`, `smart_scanner_engine_test.dart`.

---

## 5. Known Limitations & Remaining Checks

1. **iOS Compilation:** `AppDelegate.swift` (`PDFKit` bridge) was written cleanly in Swift without modifying `.pbxproj`, **but cannot be compiled or XCTest-verified on Windows 11** (requires macOS + Xcode + iPhone). Also note `ios/Runner/Info.plist` still needs `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, and `NSFaceIDUsageDescription` before iOS device testing.
2. **Real-World Camera Benchmarks:** Synthetic benchmark results do not substitute for physical camera captures on textured surfaces, curved book pages, and specular glare.
3. **Pre-existing Non-P1 Notices:** `flutter analyze` retains 27 Flutter 3.47+ info notices (`material.dart → material_ui.dart`, `cupertino.dart → cupertino_ui.dart`) and 2 `prefer_const_constructors` infos in `pdf_toolkit_service.dart`. `dart_pdf` still logs `Helvetica has no Unicode support` in `v3_features_test.dart` (addressed in P4 OCR/Searchable PDF).
4. **Build / Hardware Validation (Verified):**
   - `flutter analyze --no-fatal-infos`: Exit `0` (**0 errors, 0 warnings**, 32 info notices).
   - `flutter test`: **55 / 55 passed** (46 existing V3 tests + 9 new V4 P1 tests including V3 vs V4 benchmark, free-format geometry, homography stability, coordinate mapping, `ScannerWorker` isolate, and mocked `NativePdfRenderer`).
   - `flutter build apk --debug`: Succeeded (`build\app\outputs\flutter-apk\app-debug.apk`), compiling both Dart and Kotlin `PdfRendererChannel.kt`.
   - Physical device install: Installed onto Samsung Galaxy M12 (`SM_M127G`, `RZ8T10QC37X`) via `adb install -r` → `Success`; launched `com.creativescan.app/.MainActivity` (**PID `24010`**).
   - *Note:* One transient `storage.googleapis.com` read timeout occurred during initial Gradle debug artifact download; Gradle's built-in retry #1 succeeded cleanly.
