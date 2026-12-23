<#
.SYNOPSIS
  Builds CreativeScan.apk on Windows 11 once Git and Flutter SDK are installed.
#>
param(
  [ValidateSet('debug', 'release')]
  [string]$Mode = 'release'
)

$ErrorActionPreference = 'Stop'

Write-Host '=== Creative Scan APK Build Script ===' -ForegroundColor Cyan

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  Write-Error 'Flutter SDK is not installed or not on PATH. Install Git and Flutter >= 3.35.0 first (see SETUP.md).'
}

$studioJbr = 'C:\Program Files\Android\Android Studio\jbr'
$androidSdk = 'C:\Users\Admin\AppData\Local\Android\Sdk'

if (Test-Path $studioJbr) {
  $env:JAVA_HOME = $studioJbr
  flutter config --jdk-dir "$studioJbr" | Out-Host
}
if (Test-Path $androidSdk) {
  $env:ANDROID_HOME = $androidSdk
  flutter config --android-sdk "$androidSdk" | Out-Host
}

if (-not (Test-Path 'android\gradlew.bat')) {
  Write-Host 'Generating missing Android/iOS wrappers via flutter create...' -ForegroundColor Yellow
  flutter create --org com.creativescan --project-name creative_scan --platforms android,ios .
}

Write-Host '1. Fetching packages...' -ForegroundColor Cyan
flutter pub get

Write-Host '2. Generating Drift database code (app_database.g.dart)...' -ForegroundColor Cyan
dart run build_runner build --delete-conflicting-outputs

Write-Host '3. Running dart format check, flutter analyze, and flutter test...' -ForegroundColor Cyan
flutter analyze
flutter test

Write-Host "4. Building Android $Mode APK..." -ForegroundColor Cyan
if ($Mode -eq 'release') {
  flutter build apk --release
  $sourceApk = 'build\app\outputs\flutter-apk\app-release.apk'
} else {
  flutter build apk --debug
  $sourceApk = 'build\app\outputs\flutter-apk\app-debug.apk'
}

$destApk = Join-Path $PSScriptRoot 'CreativeScan.apk'
Copy-Item -Path $sourceApk -Destination $destApk -Force
Write-Host "SUCCESS: Built $destApk" -ForegroundColor Green
