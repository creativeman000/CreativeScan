# Creative Scan — Privacy & Security Architecture

> **Status:** Design specification complete (Stage 1).  
> **End-to-End Encryption Status:** **NOT implemented yet.** Cloud backups are disabled and no network permission exists in the main Android manifest. End-to-end encryption will only be marked complete after Stage 12 (encrypted Drive backup, key recovery, and restore) and Stage 15 (local encryption & app lock) are implemented and verified with automated tests.

---

## 1. Privacy Principles & Defaults

- **Offline-first:** Every core workflow (scanning, cropping, enhancement, library, OCR, PDF export) operates offline without a Google account.
- **Zero telemetry:** No ads, analytics SDKs, crash reporters that transmit document data, tracking identifiers, or remote OCR APIs.
- **App-private storage:** All documents, thumbnails, SQLite databases, and temporary files reside inside app-private storage (`getApplicationSupportDirectory()`).
- **Cloud backup off by default:** Google Drive backup stays disabled until the user generates **and verifies** a recovery key and explicitly opts in.
- **Least-privilege permissions:** Stage 1 requests zero runtime permissions and omits `INTERNET` from `android/app/src/main/AndroidManifest.xml` (`INTERNET` appears only in `debug/AndroidManifest.xml` for Flutter DevTools/hot reload).
- **No sensitive logging:** `PrivacySafeLogger` never logs document text, OCR text, images, passwords, OAuth tokens, recovery phrases, or encryption keys.
- **OS backup exclusion:** Android disables Auto Backup (`android:allowBackup="false"`) and excludes all domains in `backup_rules.xml` and `data_extraction_rules.xml`. On iOS, `NSURLIsExcludedFromBackupKey` and `NSFileProtectionComplete` will be applied whenever document files are created in Stages 3, 8, and 15.

---

## 2. Threat Model

| Asset | Threat | Control | Current Stage Status |
| :--- | :--- | :--- | :--- |
| Document images, OCR text, thumbnails, titles | Cloud provider (Google Drive) reading content | Client-side authenticated encryption (AES-256-GCM) with opaque blob filenames before upload | Designed (Stage 12) |
| Cloud backup integrity | Tampering, bit-rot, truncation, or swapped blobs in Drive | AES-256-GCM authentication tag + AAD binding (`blobId`, `schemaVersion`, `docId`, `revision`) — reject on failure without exposing partial plaintext | Designed (Stage 12) |
| Local device files | Casual access, stolen unlocked phone, other apps | App-private storage + optional biometric app lock + planned local file encryption (DEK wrapped by Keystore/Keychain) | Partial (Stage 1 private dirs + Android backup exclusion; Stage 15 encryption/lock) |
| Encryption & recovery keys | Key leakage via logs, OS backup, or Drive | Store local wrapped keys only in Android Keystore / iOS Keychain (`flutter_secure_storage`); never upload plaintext recovery keys; never log key material | Designed (Stage 12 & 15) |
| Exported / shared files | Recipient or external app receiving unencrypted copies | Explicit user disclosure that exported/shared files leave app control and may be unencrypted | Disclosed in Settings UI & docs |
| Metadata leaked to Drive | Correlation attacks via filenames or access patterns | Random opaque blob IDs (`uuid`); **honest disclosure** that Drive still sees blob sizes, upload timestamps, request counts, and account activity | Disclosed in Cloud UI & docs |
| Conflicting revisions across devices | Silent overwrite / data loss | Revision numbers + conflict flag (`conflictDetected`); prompt user before overwriting | Schema ready (Stage 12 UI) |

### Explicitly Out of Scope (Honest Limitations)
- Compromised OS/root/jailbroken device with active malware reading unlocked memory.
- Physical screen capture or shoulder surfing while a document is displayed.
- Files the user explicitly exports/shares to external apps, email, or public storage.
- Google Drive traffic metadata (file sizes, upload times, IP address, Google account identity).

---

## 3. Planned Cryptographic Design (Stages 12 & 15)

- **Library choice:** Maintained, audited Dart/native package `cryptography` (`^2.9.0`, Apache-2.0, pub.dev verified) paired with `flutter_secure_storage` (`^10.3.1`, BSD-3-Clause) for Keystore/Keychain protection. No custom cryptographic algorithms.
- **Algorithm:** **AES-256-GCM** (authenticated encryption with associated data).
- **Nonces:** Cryptographically random **96-bit (12-byte) unique nonce** generated per encryption operation under a given key. Never reuse a `(key, nonce)` pair; rotate DEK before large message counts.
- **Ciphertext envelope format (binary header + payload):**
  1. Magic bytes + format version (e.g., `CSB1`)
  2. Algorithm ID (`AES-256-GCM`)
  3. Key ID / wrapping descriptor (no plaintext key)
  4. 12-byte random nonce
  5. Ciphertext (encrypted payload — document image bytes + sensitive metadata JSON)
  6. 16-byte GCM authentication tag
- **Associated Authenticated Data (AAD):** Includes format version, opaque `remoteBlobId`, `documentId`, and `revision` so blobs cannot be silently swapped or replayed across documents.
- **No silent downgrade:** If encryption or key access fails, abort the upload/write cleanly and keep the existing local document intact.

---

## 4. Key Hierarchy & Lifecycle

```text
User Recovery Key (256-bit high-entropy secret, shown once for offline storage)
        │
        ▼ (HKDF / KDF-derived wrapping key — see Review Item #1)
  Master Vault Key (MVK, 256-bit random)
        │
        ├── Wrapped locally by Android Keystore / iOS Keychain (KEK)
        │       └── Used for seamless offline unlock & local encryption (Stage 15)
        │
        ├── Wrapped by Recovery Key (optional user passphrase + Argon2id — Review Item #2)
        │       └── Stored encrypted or exported offline as user-kept Recovery Kit
        │
        └── Wraps per-document Data Encryption Keys (DEK, 256-bit random per document)
                ├── Encrypts local images, thumbnails, OCR text & metadata
                └── Encrypts Drive backup blobs (opaque filename: <uuid>.csenc)
```

### Lifecycle Rules
1. **Creation:** Generated with OS CSPRNG only when local encryption or cloud backup setup starts.
2. **Local protection:** Hardware-backed Android Keystore / iOS Keychain where available (`flutter_secure_storage`).
3. **App lock vs. file encryption:** Biometric app lock gates UI access only and **is separate from** file-level encryption. This distinction is shown directly in Settings.
4. **Recovery verification:** Before the first cloud backup is permitted, the user must re-enter or verify a random subset/full recovery key. Backup stays locked off until verification succeeds (`PrivacySettings.canEnableCloudBackup`).
5. **Key loss warning:** Losing both device keys and the recovery key renders encrypted backups permanently unrecoverable.
6. **Zeroization:** Best-effort clearing of temporary decrypted byte buffers and prompt cleanup of `temp_processing/` files after processing/export/preview.
7. **Deletion separation:** Local deletion (Recycle Bin → permanent delete with confirmation) and cloud backup deletion are always separate, explicit actions.

---

## 5. Google Drive Disclosure (Stage 12)

- **Scope:** Least-privilege `https://www.googleapis.com/auth/drive.file` (access only to files created/opened by Creative Scan).
- **Planned folder layout:**
  ```text
  Creative Scan/
    Documents/   (opaque encrypted document bundles only)
    PDFs/        (reserved — never upload plaintext PDFs automatically)
    Images/      (reserved — never upload plaintext images)
    Exports/     (reserved — user-initiated only with clear warning)
    Backups/     (encrypted vault manifest + key-wrap metadata)
  ```
- **Never uploaded automatically:** Plaintext OCR text, thumbnails, temporary files, plaintext exports, document titles, passwords, or plaintext recovery keys.
- **What Google Drive can still see:** Encrypted file sizes (approximate document size), upload/download timestamps, request frequency, opaque filenames, and Google account activity.

---

## 6. Design Decisions Flagged for Review (Before Stage 12/15 Code)

1. **Recovery Key Format & KDF:** Decide between (a) 24-word BIP39-style mnemonic vs. (b) 32-byte Base32 recovery code + optional user-chosen vault passphrase with `Argon2id` (memory-hard KDF tuned for budget Android devices — 16–64 MB RAM).
2. **Passphrase-Wrapped Recovery Blob vs. Offline-Only Recovery Key:** Storing a passphrase-wrapped MVK on Drive enables restore with *passphrase only* but adds brute-force exposure if the passphrase is weak; requiring the high-entropy recovery key offline avoids that risk at the cost of usability. Recommend requiring the high-entropy recovery key (or combining both carefully).
3. **Database-Level Encryption:** Should Drift SQLite itself be encrypted with SQLCipher (`sqlcipher_flutter_libs`) in Stage 15, or should Drift hold only opaque IDs/non-sensitive timestamps while sensitive fields (`title`, `extractedOcrText`, paths) are encrypted per-column with AES-256-GCM? Column-level encryption avoids SQLCipher binary size/licensing/build overhead on budget Android, while SQLCipher encrypts the entire DB file at rest. Needs explicit sign-off before Stage 15.
4. **Thumbnail & PDF Cache Exposure:** Android/iOS OS preview renderers and external share intents require decrypted temporary files or memory streams; define exact max lifetime and crash-recovery cleanup (`clearTemporaryFiles()` on every app start in Stage 3+).
5. **Key Rotation & Multi-Device Revocation:** Define policy when a user loses a device and wants to rotate the MVK and re-encrypt backups without causing silent data loss on an offline second device.
6. **Hardware Keystore Unavailable Fallback:** On older/budget Android devices without StrongBox/TEE, document fallback to software-backed Android Keystore and warn clearly if needed.

---

## 7. Security & Privacy Acceptance Criteria

These criteria are tracked across upcoming stages and **must not** be marked passed until verified by real automated tests:

- [x] Stage 1: Fresh install omits `INTERNET` from main Android manifest, disables Android Auto Backup, keeps `cloudBackupEnabled == false`, and has zero ads/analytics/remote OCR.
- [x] Stage 1: `PrivacySafeLogger` redacts passwords, tokens, keys, recovery phrases, and OCR text (unit test written; execution pending Flutter SDK).
- [ ] Stage 3+: Scanning, editing, OCR, and PDF export work fully offline.
- [ ] Stage 12: Uploaded backup files contain zero plaintext document content or sensitive filenames (mock Drive tests).
- [ ] Stage 12: Wrong keys and tampered ciphertext fail safely without exposing partial plaintext.
- [ ] Stage 12: Restore on a clean install / new device succeeds using the recovery method.
- [ ] Stage 12: Failed uploads never delete or corrupt local documents.
- [ ] Stage 15: Temporary files and logs never leak sensitive content; biometric lock & local encryption verified on Android (and iOS on macOS).
