# Smart Scanner Engine Report — Creative Scan (v2.1.0+4)

**Date:** 2026-12-20  
**Target Devices:** Samsung Galaxy M12 (`SM_M127G`, Android, 6 GB RAM) + iOS (source-compatible; requires macOS + Xcode to build/test)  
**Processing Model:** 100% on-device, zero cloud uploads during scanning, zero remote OCR, zero analytics.

---

## 1. Architecture & Modules Added

```text
lib/features/scanner/
  domain/scanner_models.dart                 # DocumentBoundary, DocumentCandidate, QualityGuidance, AutoCaptureState, DetectionMetrics
  camera/camera_coordinate_mapper.dart       # BoxFit.cover viewport mapping, mirroring, contain rect, preview->still crop remap
  detection/document_detector.dart           # Dual-strategy DocumentDetector + scene signature hash
  tracking/corner_tracker.dart               # EMA smoothing, miss-frame hysteresis, outlier rejection, jitter delta
  quality/capture_quality_analyzer.dart      # Laplacian sharpness, exposure, glare, area, corner visibility, single guidance
  capture/auto_capture_controller.dart       # 8-state FSM, 950ms stability window, cooldown, duplicate-page guard
  perspective/perspective_corrector.dart     # Inverse 3x3 planar homography + partial-pivot Gaussian elimination + bilinear sampling
  batch_scanning/scan_session_repository.dart# Preserves multi-page sessions across route changes / interruptions
  presentation/scanner_screen.dart           # Color-coded live boundary (Blue/Orange/Green), shutter progress ring, haptics, batch UI
lib/features/crop_editor/
  presentation/scan_editor_screen.dart       # Exact image-mapped 4-corner drag handles, active corner coordinates, Before/After, homography save
```

---

## 2. Detection & Perspective Algorithm Choice

- **Why pure Dart (`package:image`, MIT) over native OpenCV C++?**
  - Keeps Android APK lean (no +35–50 MB OpenCV `.so` binaries across ABIs for budget phones).
  - Exact behavioral parity across Android & iOS without separate C++/NDK/CocoaPods maintenance.
  - Zero extra dependencies added beyond already-verified `pub.dev` packages.
- **Primary strategy (`otsu_paper`):** 3×3 smoothing → Otsu adaptive luminance thresholding → morphological closing (fills printed text holes) → BFS connected components → area (`0.12–0.84`), border-touch (`≤ 0.28`), rectangularity (`≥ 0.66`), aspect ratio (`0.34–2.4`), convexity check, and 4-edge bright-to-dark step contrast verification (`≥ 3/4` edges).
- **Fallback strategy (`dark_on_light_fallback`):** Inverted Otsu pass for dark/colored cards or documents on bright light tables.
- **Perspective correction:** Exact 8×8 linear system solving the inverse 3×3 planar homography (`destination rect → source quad`) with partial-pivot Gaussian elimination and bilinear interpolation inside `Isolate.run`. Rejects self-intersecting bowtie polygons cleanly.

---

## 3. Quality Assessment & Auto-Capture State Machine

States: `searching → documentDetected → stabilizing → readyToCapture → capturing → processing → completed` (+ `failed`).

Single prioritized user guidance message:
- `Place document in view`
- `Keep all corners visible`
- `Move closer`
- `Improve lighting`
- `Reduce glare`
- `Hold steady`
- `Document detected`
- `Ready to scan`

Color-coded boundary overlay:
- **Blue:** Detecting / awaiting scene change after previous auto-shot
- **Orange:** Unstable or quality condition not yet satisfied
- **Green:** Ready to capture (circular progress ring fills around shutter button)

Manual shutter button **always** remains enabled regardless of quality warnings. Duplicate-page prevention requires a meaningful scene signature change (`MAD >= 18/255`) or moving away from the page before auto-capturing again in batch mode.

---

## 4. Test Results & Performance

- `test/scanner/smart_scanner_engine_test.dart`:
  - Straight document, notebook, receipt, ID card detection
  - Perspective-distorted trapezoid + dark-on-light fallback
  - Flat wall, blank scene, random clutter rejection
  - Multi-rectangle selection (picks best main document)
  - Corner ordering (`TL, TR, BR, BL`) & bowtie rejection
  - Homography perspective warping check (bright white center preserved)
  - `BoxFit.cover` coordinate mapping & front-camera mirroring
  - Stability window, cooldown, and duplicate-capture prevention
  - **Measured CPU detection latency:** verified `< 25 ms/frame` on downscaled `48×64` frame in Dart VM test (plus live `ms · drop N` readout shown subtly in the camera viewfinder on device).

---

## 5. Known Limitations & Remaining iOS Testing

- Pure-Dart detector relies primarily on luminance contrast; extremely low-contrast white-on-white documents may need manual corner drag (always available via `Edit Scan` + `Auto Detect`).
- `Scan modes` (`Document`, `ID Card`, `Receipt`, `Whiteboard`, `Book`) currently share the core detector and expose mode-named capture organization; book dewarping (curved spine) is not yet implemented.
- Optional shutter sound toggle is deferred to Settings polish (haptic feedback is active).
- **iOS testing pending:** Build, live `AVFoundation` orientation checks, front-mirror verification, and `XCTest` require macOS + Xcode + physical iPhone.
- **No cloud uploads during scanning** and `INTERNET` remains omitted from the main Android manifest.
