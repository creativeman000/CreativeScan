# Development Plan — Creative Scan (18 Stages)

| Stage | Title | Privacy & Core Deliverables | Status |
| :--- | :--- | :--- | :--- |
| **1** | **Flutter foundation** | Clean Architecture, Riverpod 3, GoRouter, Light/Dark/AMOLED themes, 5-tab shell, Drift schema foundation, privacy defaults, Android backup exclusions, `docs/PRIVACY_SECURITY.md`, Stage 1 tests & docs | **Code complete; SDK verification pending** |
| 2 | Premium UI & navigation | Refined visual polish, custom brand icons/splash, adaptive transitions, theme persistence via Drift `AppPreferences` | Not started |
| 3 | Camera & gallery import | CameraX/AVFoundation capture, focus, flash, blur check, batch gallery & PDF import into app-private storage, startup temp cleanup, iOS `NSURLIsExcludedFromBackupKey` | Not started |
| 4 | Document edge detection | On-device four-corner detection & real-time overlay (OpenCV compatibility check first) | Not started |
| 5 | Cropping & perspective correction | Interactive corner editor, perspective warp, rotation, flip | Not started |
| 6 | Image enhancement | 8 presets, manual adjustments, shadow/whitening/noise tools, before/after comparison, reversible originals | Not started |
| 7 | Multi-page editor | Drag-and-drop reorder, add/delete/duplicate/rotate, draft saving, undo/redo, merge/split | Not started |
| 8 | Local database & document library | Full Drift CRUD, folders, tags, favorites, recycle bin with restore & permanent delete confirmation | Not started |
| 9 | PDF generation & PDF tools | Offline PDF builder (page sizes, margins, compression, page numbers, optional password protection) | Not started |
| 10 | OCR & searchable PDF | Verify on-device English, Hindi, Marathi (Devanagari) models; editable text, page links, searchable PDF; honest handwriting limits | Not started |
| 11 | Word, Excel & other exports | Modular export engine (DOCX, XLSX, PPTX, TXT, JPG, PNG, WebP, TIFF, CSV, HTML, Markdown, ZIP) with unencrypted export warning & cancel support | Not started |
| 12 | Encrypted Google Drive integration | `drive.file` scope, AES-256-GCM client-side encryption, opaque filenames, recovery-key creation & verification gate, conflict handling, offline queue, Wi-Fi-only uploads, separate local/cloud deletion, mock Drive tests | Not started |
| 13 | Advanced scanning modes | ID card, receipt, book, business card, whiteboard, QR, signatures, watermarks, annotations, auto-naming, duplicate detection | Not started |
| 14 | Optional AI intelligence | Strictly opt-in summaries, translation, and Q&A requiring explicit consent before any document content leaves the device | Not started |
| 15 | Privacy & security hardening | Local file encryption at rest (pending Review Item #3: column-level vs SQLCipher), Keystore/Keychain wrapping, biometric app lock (clearly separate from encryption), temp file audit | Not started |
| 16 | Performance optimization | Budget Android profiling, isolate processing, thumbnail caching, streaming encrypted uploads, low-storage handling, battery tuning | Not started |
| 17 | Android & iOS testing | Full integration tests, device testing on Android (Windows) and iOS (macOS/Xcode), privacy & tamper test verification | Not started |
| 18 | Release preparation | Release signing (`key.properties`), store privacy labels, final audit of `docs/PRIVACY_SECURITY.md`, reproducible build check | Not started |

## Privacy Acceptance Gates

- **Do not claim end-to-end encryption is complete** until Stage 12 backup, key recovery, tamper rejection, and cross-device restore tests all pass.
- **Resolve all 6 design decisions** in [docs/PRIVACY_SECURITY.md](docs/PRIVACY_SECURITY.md#6-design-decisions-flagged-for-review-before-stage-1215-code) before implementing Stage 12 or Stage 15 cryptography.
