# Security Policy — Creative Scan 4.0

## Supported Versions

| Version | Supported |
| --- | :---: |
| `4.0.x` | Yes |
| `< 4.0` | No (upgrade recommended) |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities, cryptographic flaws, or data-exposure bugs.

Instead, report vulnerabilities privately via **GitHub Private Vulnerability Reporting** (`Security` tab → `Report a vulnerability` on the repository). Include:
- Affected version and platform (Android/iOS)
- Steps to reproduce (using synthetic/non-sensitive sample files)
- Potential impact and suggested mitigation, if known

## Security Controls Implemented

- **Client-Side E2EE Vault (`lib/core/security/e2ee_crypto_service.dart`):**
  - Uses maintained `cryptography` (`^2.9.0`, Apache-2.0) — zero custom crypto primitives.
  - **AES-256-GCM** (`CSB1` envelope) with unique 96-bit CSPRNG nonce per encryption and 128-bit authentication tag.
  - Associated Authenticated Data (`AAD`) binding format version, opaque `blobId`, `documentId`, and `revision`.
  - **HKDF-SHA256** key derivation from 256-bit recovery key.
  - Rejects wrong key, tampered ciphertext, truncated blobs, or mismatched AAD with `CryptoFailure` — never returns partial plaintext.
- **Recovery Key (`lib/core/security/recovery_key_service.dart`):** 256-bit Base32 grouped key; only a SHA-256 fingerprint is stored locally; never uploaded in plaintext.
- **Keystore / Keychain (`lib/core/security/secure_key_store.dart`):** `flutter_secure_storage` backed by Android Keystore and iOS Keychain.
- **App Lock (`biometric_lock_service.dart`, `pin_lock_service.dart`):** Biometric lock and salted SHA-256 PIN stored in Keystore/Keychain (distinct from file encryption).
- **Zero-Network Main Android Manifest:** `INTERNET` permission is intentionally omitted from `android/app/src/main/AndroidManifest.xml`.
- **Android Auto-Backup Exclusion:** `allowBackup="false"`, `backup_rules.xml`, and `data_extraction_rules.xml`.
- **Privacy-Safe Logging:** `PrivacySafeLogger` defensively redacts passwords, tokens, keys, recovery phrases, and OCR text.

## Known Limitations (Honest Disclosure)

- **Local raw files on disk** (captured JPGs, PDFs, thumbnails, and SQLite OCR text) reside in app-private storage and are **not yet transparently encrypted at rest**.
- **Live Google Drive OAuth credentials** are not bundled; production cloud upload requires supplying your own OAuth client (`drive.file` scope).
- **PIN lock hashing** currently uses single-round salted SHA-256 (planned upgrade to PBKDF2-HMAC-SHA256 + constant-time comparison).
- **Release signing:** Copy `android/key.properties.example` to `android/key.properties` for production store releases; otherwise Gradle falls back to debug signing so contributors can build locally.
