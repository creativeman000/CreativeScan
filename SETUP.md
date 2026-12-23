# Setup Guide — Windows 11

## Toolchain Status Detected on This Machine

- **Android Studio:** Installed (`C:\Program Files\Android\Android Studio`)
- **OpenJDK 21 (bundled with Android Studio):** `C:\Program Files\Android\Android Studio\jbr`
- **Android SDK:** Installed (`C:\Users\Admin\AppData\Local\Android\Sdk` — `android-34`, `android-36`, build-tools `35.0.0` & `36.1.0`, `adb.exe`, emulator `android-36.1`, `android-sdk-license`)
- **Android `cmdline-tools`:** Missing (install via Android Studio → SDK Manager → SDK Tools → *Android SDK Command-line Tools (latest)* if licenses need accepting)
- **Git:** Not installed yet (per your request, not installed automatically)
- **Flutter & Dart SDK:** Not installed yet
- **iOS Build Toolchain:** Requires macOS + Xcode (cannot build iOS binaries on Windows)

---

## 1. Install Prerequisites (One-Time)

1. Install **Git for Windows** (your preferred method / installer from `https://git-scm.com/download/win`).
2. Install the latest stable **Flutter SDK** (`>= 3.35.0`, Dart `>= 3.9.0`) to `C:\src\flutter` and add `C:\src\flutter\bin` to your User `PATH`.
3. Set environment variables (PowerShell or System Environment Variables):
   - `ANDROID_HOME` = `C:\Users\Admin\AppData\Local\Android\Sdk`
   - `JAVA_HOME` = `C:\Program Files\Android\Android Studio\jbr`
   *(Important: the default `java.exe` currently on Machine `PATH` points to Oracle `jre1.8.0_471`; pointing `JAVA_HOME` to Android Studio's JBR 21 ensures Gradle 8.x works cleanly.)*
4. Configure Flutter:
   ```powershell
   flutter config --android-sdk "C:\Users\Admin\AppData\Local\Android\Sdk"
   flutter config --jdk-dir "C:\Program Files\Android\Android Studio\jbr"
   flutter doctor -v
   ```

---

## 2. Finish Generating Platform Wrappers & Codegen

From `p:\CreativeScan`:

> **Tip:** Before running `flutter create`, keep a quick backup of `pubspec.yaml`, `analysis_options.yaml`, `lib/`, `test/`, `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/res/xml/`, and `ios/Runner/Info.plist` (or review the diff carefully with Git).

```powershell
# Generates missing Gradle wrapper, launcher mipmaps, and ios/Runner.xcodeproj
flutter create --org com.creativescan --project-name creative_scan --platforms android,ios .

# Install verified dependencies
flutter pub get

# Generate Drift database code (lib/data/database/app_database.g.dart)
dart run build_runner build --delete-conflicting-outputs
```

In Xcode on macOS later, confirm:
- `PRODUCT_BUNDLE_IDENTIFIER` = `com.creativescan.app`
- Display Name = `Creative Scan`

---

## 3. Format, Analyze, Test & Build (Stage 1 Verification)

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```
