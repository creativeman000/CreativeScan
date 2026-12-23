# Testing Strategy & Results — Creative Scan

## Actual Stage 1 Execution Status (Windows 11)

> **Honest reporting:** Flutter SDK, Dart SDK, and Git are **not installed** in this environment yet. Therefore:
> - `dart format`: **NOT RUN**
> - `flutter analyze`: **NOT RUN**
> - `flutter test`: **NOT RUN**
> - `flutter build apk --debug`: **NOT RUN**
> - iOS build / XCTest: **NOT AVAILABLE** (requires macOS + Xcode)
>
> No test results have been fabricated or assumed. Run the commands in [SETUP.md](SETUP.md#3-format-analyze-test--build-stage-1-verification) once Flutter and Git are installed.

---

## Stage 1 Automated Tests Created

| File | Scope | What It Verifies | Platform |
| :--- | :--- | :--- | :--- |
| `test/core/format_utils_test.dart` | Unit | Byte-size formatting and relative timestamp formatting | Cross-platform (Dart VM) |
| `test/core/privacy_safe_logger_test.dart` | Unit | Redaction of passwords, tokens, keys, recovery phrases, OCR text, and truncation of long strings | Cross-platform (Dart VM) |
| `test/domain/privacy_settings_test.dart` | Unit | Cloud backup OFF by default, Wi-Fi-only ON, recovery-key gate blocks cloud backup, zero ads/remote OCR constants | Cross-platform (Dart VM) |
| `test/data/app_database_test.dart` | Unit (Drift in-memory) | Privacy default seeding on DB creation, upsert, favorites, storage sum, recycle bin soft-delete/restore, permanent delete | Windows / Android / macOS |
| `test/app/app_widget_test.dart` | Widget | Home offline-first empty state, 5-tab navigation, AMOLED theme switching, tablet `NavigationRail` layout | Cross-platform (Flutter test runner) |

---

## Planned Privacy & Security Acceptance Matrix (Upcoming Stages)

| Criterion | Stage | Test Environment |
| :--- | :--- | :--- |
| Fresh install makes no cloud requests before consent | Stage 1 (manifest audit) + Stage 12 (mock network client) | Windows / Android + macOS / iOS |
| Scanning and editing work offline | Stages 3–7 | Android emulator/device + iOS (macOS) |
| Uploaded backups contain no plaintext document content or sensitive filenames | Stage 12 (mock Drive) | Cross-platform Dart unit tests |
| Wrong keys and modified ciphertext fail safely (no partial plaintext) | Stage 12 & 15 | Cross-platform Dart unit tests |
| Backup restore succeeds on clean install using recovery method | Stage 12 (mock Drive) | Android + iOS (macOS) |
| Failed uploads preserve local documents intact | Stage 12 | Cross-platform Dart unit tests |
| Logs and temporary files do not expose sensitive content | Stage 1 + Stage 15 | Android + iOS (macOS) |
| Biometric app lock & Keystore/Keychain behavior | Stage 15 | Physical Android device + Physical iOS device (macOS) |
