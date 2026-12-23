<p align="center">
  <img src="assets/icons/creative_scan_logo_512.png" width="108" alt="Creative Scan Logo" />
</p>

<h1 align="center">Creative Scan</h1>

<p align="center">
  An open-source, offline-first, privacy-first document scanner for Android and iOS built with <strong>Flutter</strong>.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-blue.svg" /></a>
  <img alt="Version" src="https://img.shields.io/badge/Version-4.0.0-0D9488.svg" />
  <img alt="Platform" src="https://img.shields.io/badge/Platform-Android%20%7C%20iOS-2563EB.svg" />
  <img alt="Offline First" src="https://img.shields.io/badge/Privacy-Offline%20First-10B981.svg" />
</p>

---

## Highlights (v4.0.0)

- **Universal Free-Format Document Detection (Pure Dart)** — Detects arbitrary rectangular documents without hardcoded A4 restrictions: A3, A4, A5, receipts (including narrow thermal strips), newspapers, notebooks, certificates, ID cards, visiting cards, and wide banners/cards.
- **Multi-Strategy CV Pipeline** — Independently configurable `otsu_paper`, `dark_on_light_fallback`, `adaptive_shadow` (integral-image illumination normalization), and `sobel_canny` (NMS + hysteresis + enclosed region fill), paired with `approxPolyDP` 4-corner fitting, subpixel Sobel refinement, and tilted-normal edge scoring.
- **Persistent Background Worker (`ScannerWorker`)** — Runs live YUV420 frame detection, still-image analysis, and homography warps in a single long-lived Dart `Isolate` (zero UI-thread blocking, zero per-frame isolate spawning).
- **Exact Coordinate Mapping & Crop Editor** — 5-space coordinate mapping (`sensor → preview → viewport → still image → crop editor`), 2.4× zoomed corner magnifier loupe, manual override lock, and optional output presets (`Free`, `A4`, `A3`, `A5`, `Letter`, `Legal`).
- **Validated Free-Format Perspective Correction** — Natural output dimensions `W = max(dist(TL,TR), dist(BL,BR))`, `H = max(dist(TL,BL), dist(TR,BR))`, determinant/pivot condition checks, proportional `4800 px` max-edge cap, and EXIF orientation baking.
- **Fast Startup & Smooth Rendering** — Tuned decoded image cache (`36 MiB` / 80 items), SQLite WAL mode, deferred storage calculation, async `cacheWidth`-bounded thumbnails (no synchronous `existsSync()` on the UI thread), and `RepaintBoundary`-isolated cards.
- **Native PDF Rendering Bridge** — Read-only `MethodChannel` backed by Android `PdfRenderer` and iOS `PDFKit` (preserves original PDF bytes untouched + streaming SHA-256 hashing).
- **On-Device OCR & Search** — Offline Google ML Kit OCR for **English**, **Hindi (हिन्दी)**, and **Marathi (मराठी)**, receipt & business card parsers, and local full-text search across titles, tags, notes, and OCR text.
- **PDF Toolkit & Exports** — Template PDFs, ID card front/back sheet, watermarking, image-re-encode compression with honest size deltas, visual signature pad (PNG), and PDF/JPG/PNG export & native sharing. *(Additional formats are modularly scaffolded and gated in the UI as Coming Soon.)*
- **Privacy-First E2EE Vault** — Client-side **AES-256-GCM** (`CSB1` envelope) + **HKDF-SHA256** key wrapping + Android Keystore / iOS Keychain storage + 256-bit Base32 recovery key + biometric & salted SHA-256 PIN app lock.

---

## Privacy Defaults & Honest Disclosures

| Property | Status in v4.0.0 |
| --- | --- |
| Works completely offline without a Google account | **Yes** |
| Ads, analytics, trackers, or remote OCR | **None** |
| Main Android manifest `INTERNET` permission | **Omitted** (`debug/` only for DevTools) |
| Android automatic cloud/OS backups | **Disabled** (`allowBackup="false"`) |
| Cloud backup default | **OFF** until recovery key setup & explicit opt-in |
| Live Google Drive OAuth transport | Abstracted (`CloudDriveClient`); bring your own OAuth client (`drive.file`) |
| Transparent local at-rest encryption for raw JPG/PDF/SQLite | **Not yet implemented** (app-private storage only; planned) |
| Visual Signature Pad vs. cryptographic digital signature | Saves a visual PNG signature image (not a PKI/certified digital signature) |
| iOS compilation & XCTest | Source & `Info.plist` ready; requires macOS + Xcode + iPhone |

See [SECURITY.md](SECURITY.md) and [docs/PRIVACY_SECURITY.md](docs/PRIVACY_SECURITY.md) for the full threat model.

---

## Architecture

Clean Architecture with **Riverpod 3**, **GoRouter**, and **Drift (SQLite v2)**:

```text
lib/
  app/                 # Root widget, Material 3 themes (Light/Dark/AMOLED), GoRouter shell
  core/                # Constants, security vault (AES-256-GCM, HKDF, Keystore), logging, shared widgets
  data/                # Drift SQLite database (WAL, v1->v2 migration) & repository implementations
  domain/              # Entities & repository contracts
  features/
    home/              # Dashboard, quick actions, recent docs, deferred storage stats
    scanner/           # Universal detection, tracking, homography, ScannerWorker, native PDF bridge
    crop_editor/       # 4-corner editor, 2.4x loupe, filters, adjustments, output presets
    document_library/  # Folders, favorites, recycle bin, grid/list views, folder-to-PDF export
    document_editor/   # Multi-page editor history (undo/redo, reorder, merge, split)
    image_enhancement/ # Non-destructive filters & isolate processing
    ocr/               # On-device ML Kit OCR (EN/HI/MR)
    export/            # Modular export service & Export Center UI
    tools/             # PDF toolkit, receipt/card parsers, visual signature pad
    cloud/             # Encrypted backup service & recovery key flow
    settings/          # Theme, privacy controls, storage cleanup
    onboarding/        # Splash & onboarding screens
```

---

## Getting Started

### Prerequisites
- Flutter SDK `>= 3.35.0` (verified on Flutter `3.50.3` / Dart `3.14.3`)
- Android SDK (`minSdk = 24`, `compileSdk = 36`, `targetSdk = 36`, Java 17)
- Xcode & CocoaPods (macOS only, for iOS builds)

### Build & Run
```bash
git clone https://github.com/creativeman000/CreativeScan.git
cd CreativeScan

flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze --no-fatal-infos
flutter test

# Android debug or release APK (no secrets required; uses debug signing unless android/key.properties exists)
flutter build apk --release
```

For signed release builds, copy [android/key.properties.example](android/key.properties.example) to `android/key.properties` and supply your keystore values. Never commit `key.properties` or `.jks`/`.keystore` files.

---

## Documentation

- [docs/V4_P1_BENCHMARK_REPORT.md](docs/V4_P1_BENCHMARK_REPORT.md) — V3 vs V4 detection benchmark, corner error, latency, and changed files
- [ARCHITECTURE.md](ARCHITECTURE.md) — System architecture & database design
- [SECURITY.md](SECURITY.md) — Security controls, vulnerability reporting, and limitations
- [PRIVACY.md](PRIVACY.md) — User-facing privacy summary
- [CHANGELOG.md](CHANGELOG.md) — Release history
- [CONTRIBUTING.md](CONTRIBUTING.md) — How to contribute
- [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) — Community standards
- [SETUP.md](SETUP.md) — Detailed local setup guide
- [TESTING.md](TESTING.md) — Test matrix & device verification notes

---

## License

Licensed under the [MIT License](LICENSE). All runtime dependencies use permissive open-source licenses (`MIT`, `BSD-3-Clause`, `Apache-2.0`).
