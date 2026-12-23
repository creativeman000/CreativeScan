# Cloud Sync Report — Creative Scan 3.0

## Implemented & Tested (Mock Drive)
- `E2eeCryptoService` (AES-256-GCM, `CSB1` envelope, unique 96-bit nonces, AAD binding, HKDF-SHA256)
- `RecoveryKeyService` (256-bit Base32 grouped key + non-reversible SHA-256 fingerprint)
- `FlutterSecureKeyStore` (Android Keystore / iOS Keychain)
- `EncryptedCloudBackupService` + `MockCloudDriveClient`:
  - Refuses uploads before recovery key verification & explicit opt-in
  - Opaque `<uuid>.csenc` filenames (zero title/OCR leak)
  - Zero silent unencrypted fallback
  - Revision conflict detection (`conflictDetected`) without overwriting newer cloud revision
  - Clean-device restore using Recovery Key + `vault_wrap.csenc`
  - Upload failure preserves local state cleanly
  - Separate local and cloud deletion

## Remaining for Live Google Drive Production Sync
1. Provision Google Cloud Console OAuth 2.0 client IDs (`com.creativescan.app`, Android SHA-1 + iOS reversed client ID) with least-privilege `drive.file` scope.
2. Implement concrete `GoogleDriveApiClient` conforming to `CloudDriveClient`.
3. Schedule optional Wi-Fi-only background retries via Android `WorkManager` / iOS `BGTaskScheduler`.
