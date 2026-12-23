# Contributing to Creative Scan

Thank you for helping improve **Creative Scan**! Contributions of bug fixes, scanner improvements, accessibility updates, translations (English, Hindi, Marathi), and documentation are welcome.

## Guiding Principles

1. **Privacy first:** Never introduce ads, analytics, trackers, remote OCR, or silent network calls.
2. **Offline first:** Core scanning, editing, OCR, search, and PDF export must work with zero internet access.
3. **No secrets in git:** Never commit API keys, OAuth client secrets, keystores, or `android/key.properties`.
4. **Honest UX:** Do not add fake buttons, unverified accuracy claims, or unencrypted cloud fallbacks.
5. **Minimal dependencies:** Prefer pure Dart or native platform APIs; document the license of any new package.

## Development Workflow

1. Fork the repository and create a branch from `master` (e.g. `feat/my-feature` or `fix/edge-case`).
2. Set up the project:
   ```bash
   flutter pub get
   dart run build_runner build --delete-conflicting-outputs
   ```
3. Before opening a pull request, run:
   ```bash
   dart format --output=none --set-exit-if-changed lib test
   flutter analyze --no-fatal-infos
   flutter test
   ```
4. For scanner detection changes, run `flutter test test/scanner/v4_universal_benchmark_test.dart --reporter expanded` and include the before/after metrics in your PR description.
5. For database schema changes, add a non-destructive Drift migration and a migration unit test.
6. If you modify iOS Swift/Obj-C code or `Info.plist`, note clearly whether you compiled and tested on macOS/Xcode.

## Reporting Bugs & Suggesting Features

Use the templates under `.github/ISSUE_TEMPLATE/`. Please **never** attach real ID cards, receipts, or personal documents to public issues — use synthetic or redacted samples instead.

## License

By contributing, you agree that your contributions will be licensed under the [MIT License](LICENSE).
