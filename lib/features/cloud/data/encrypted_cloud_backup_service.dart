import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import 'package:creative_scan/core/errors/app_failure.dart';
import 'package:creative_scan/core/security/e2ee_crypto_service.dart';
import 'package:creative_scan/core/security/recovery_key_service.dart';
import 'package:creative_scan/core/security/secure_key_store.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/entities/privacy_settings.dart';

/// Opaque remote object stored in Google Drive (`Creative Scan/Documents/`).
/// Filenames NEVER contain document titles or sensitive metadata.
class EncryptedRemoteObject {
  const EncryptedRemoteObject({
    required this.opaqueFileName,
    required this.blobId,
    required this.revision,
    required this.encryptedBytes,
    required this.uploadedAt,
  });

  final String opaqueFileName;
  final String blobId;
  final int revision;
  final Uint8List encryptedBytes;
  final DateTime uploadedAt;
}

/// Abstract cloud storage transport (implemented with `drive.file` scope in
/// production or [MockCloudDriveClient] in automated tests).
abstract interface class CloudDriveClient {
  Future<void> uploadEncryptedBlob(EncryptedRemoteObject object);
  Future<EncryptedRemoteObject?> downloadEncryptedBlob(String blobId);
  Future<void> deleteEncryptedBlob(String blobId);
  Future<List<String>> listBlobIds();
}

/// Local encrypted document payload bundled before AES-256-GCM encryption.
class DocumentBackupPayload {
  const DocumentBackupPayload({
    required this.documentId,
    required this.title,
    required this.revision,
    required this.pageBytesBase64,
    this.extractedOcrText,
  });

  final String documentId;
  final String title;
  final int revision;
  final List<String> pageBytesBase64;
  final String? extractedOcrText;

  Uint8List encodeJsonBytes() {
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode(<String, Object?>{
          'documentId': documentId,
          'title': title,
          'revision': revision,
          'pages': pageBytesBase64,
          if (extractedOcrText != null) 'ocrText': extractedOcrText,
        }),
      ),
    );
  }

  static DocumentBackupPayload decodeJsonBytes(Uint8List bytes) {
    final map = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    final pages = (map['pages'] as List<Object?>? ?? const <Object?>[])
        .cast<String>();
    return DocumentBackupPayload(
      documentId: map['documentId']! as String,
      title: map['title']! as String,
      revision: (map['revision'] as num?)?.toInt() ?? 1,
      pageBytesBase64: pages,
      extractedOcrText: map['ocrText'] as String?,
    );
  }
}

/// Result of an encrypted cloud backup attempt.
class BackupUploadResult {
  const BackupUploadResult({
    required this.blobId,
    required this.opaqueFileName,
    required this.syncState,
    required this.encryptedSizeBytes,
  });

  final String blobId;
  final String opaqueFileName;
  final DocumentSyncState syncState;
  final int encryptedSizeBytes;
}

/// Orchestrates zero-knowledge encrypted backups using AES-256-GCM.
///
/// Guarantees enforced in code:
/// - Refuses upload when cloud backup is disabled or recovery key is unverified.
/// - NEVER falls back to unencrypted upload if crypto or key access fails.
/// - Uploads only opaque filenames (`<uuid>.csenc`) with encrypted payload.
/// - Detects revision conflicts without silently overwriting newer cloud copies.
/// - Keeps local deletion and cloud deletion strictly separate.
/// - Preserves local document state on upload/restore failure.
class EncryptedCloudBackupService {
  EncryptedCloudBackupService({
    required this.cryptoService,
    required this.recoveryKeyService,
    required this.keyStore,
    required this.cloudClient,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  static const String _mvkKey = 'cs_master_vault_key_v1';
  static const String _recoveryFingerprintKey = 'cs_recovery_fingerprint_v1';
  static const String _recoverySaltKey = 'cs_recovery_salt_v1';

  final E2eeCryptoService cryptoService;
  final RecoveryKeyService recoveryKeyService;
  final SecureKeyStore keyStore;
  final CloudDriveClient cloudClient;
  final Uuid _uuid;

  /// Initializes the local Master Vault Key and returns a fresh recovery key
  /// formatted for offline storage by the user. Never uploads the recovery key.
  Future<String> initializeVaultAndCreateRecoveryKey() async {
    final mvk = await cryptoService.generateKey256();
    final salt = await cryptoService.generateKey256();
    final recoveryKey = recoveryKeyService.generateFormattedRecoveryKey();
    final fingerprint = await recoveryKeyService.computeFingerprint(
      recoveryKey,
    );

    await keyStore.writeBytes(_mvkKey, mvk);
    await keyStore.writeBytes(_recoverySaltKey, salt);
    await keyStore.writeString(_recoveryFingerprintKey, fingerprint);

    E2eeCryptoService.zeroize(mvk);
    return recoveryKey;
  }

  /// Verifies the user-entered recovery key against the stored fingerprint
  /// before enabling cloud backup.
  Future<bool> verifySavedRecoveryKey(String candidate) async {
    final expected = await keyStore.readString(_recoveryFingerprintKey);
    if (expected == null) return false;
    return recoveryKeyService.verifyRecoveryKey(
      candidate: candidate,
      expectedFingerprint: expected,
    );
  }

  /// Wraps the Master Vault Key using the user's recovery key for encrypted
  /// storage inside `Creative Scan/Backups/vault_wrap.csenc`.
  Future<EncryptedRemoteObject> createEncryptedVaultKeyBackup(
    String formattedRecoveryKey,
  ) async {
    final mvk = await keyStore.readBytes(_mvkKey);
    final salt = await keyStore.readBytes(_recoverySaltKey);
    if (mvk == null || salt == null) {
      throw const CryptoFailure(
        'Vault has not been initialized yet.',
        code: 'VAULT_NOT_INITIALIZED',
      );
    }

    final recoveryBytes = recoveryKeyService.parseFormattedRecoveryKey(
      formattedRecoveryKey,
    );
    final wrappingKey = await cryptoService.deriveKeyFromRecoveryBytes(
      recoveryBytes,
      salt: salt,
    );

    final wrapped = await cryptoService.wrapKey(
      keyToWrap: mvk,
      wrappingKey: wrappingKey,
      keyId: 'vault_mvk',
    );

    // Payload stores salt (non-secret) + wrapped MVK envelope only.
    final packet = BytesBuilder(copy: false)
      ..add(salt)
      ..add(wrapped);

    E2eeCryptoService.zeroize(mvk);
    E2eeCryptoService.zeroize(recoveryBytes);
    E2eeCryptoService.zeroize(wrappingKey);

    return EncryptedRemoteObject(
      opaqueFileName: 'vault_wrap.csenc',
      blobId: 'vault_mvk_wrap',
      revision: 1,
      encryptedBytes: packet.toBytes(),
      uploadedAt: DateTime.now().toUtc(),
    );
  }

  /// Restores the Master Vault Key on a new device using the recovery key and
  /// the encrypted `vault_wrap.csenc` packet.
  Future<void> restoreVaultWithRecoveryKey({
    required String formattedRecoveryKey,
    required Uint8List vaultWrapPacket,
  }) async {
    if (vaultWrapPacket.length <= 32) {
      throw const CryptoFailure(
        'Encrypted vault key backup is invalid or truncated.',
        code: 'INVALID_VAULT_PACKET',
      );
    }
    final salt = vaultWrapPacket.sublist(0, 32);
    final wrappedEnvelope = vaultWrapPacket.sublist(32);

    final recoveryBytes = recoveryKeyService.parseFormattedRecoveryKey(
      formattedRecoveryKey,
    );
    final wrappingKey = await cryptoService.deriveKeyFromRecoveryBytes(
      recoveryBytes,
      salt: salt,
    );

    final mvk = await cryptoService.unwrapKey(
      wrappedKeyEnvelope: wrappedEnvelope,
      wrappingKey: wrappingKey,
      keyId: 'vault_mvk',
    );
    final fingerprint = await recoveryKeyService.computeFingerprint(
      formattedRecoveryKey,
    );

    await keyStore.writeBytes(_mvkKey, mvk);
    await keyStore.writeBytes(_recoverySaltKey, salt);
    await keyStore.writeString(_recoveryFingerprintKey, fingerprint);

    E2eeCryptoService.zeroize(mvk);
    E2eeCryptoService.zeroize(recoveryBytes);
    E2eeCryptoService.zeroize(wrappingKey);
  }

  /// Encrypts and uploads a document bundle using an opaque `<uuid>.csenc` name.
  ///
  /// Throws [PrivacyConsentRequiredFailure] if backup is off or recovery key
  /// is unverified. Never falls back to plaintext upload.
  Future<BackupUploadResult> uploadDocumentEncrypted({
    required DocumentRecord document,
    required DocumentBackupPayload payload,
    required PrivacySettings privacySettings,
  }) async {
    if (!privacySettings.recoveryKeyVerified ||
        !privacySettings.cloudBackupEnabled) {
      throw const PrivacyConsentRequiredFailure(
        'Encrypted backup requires a verified recovery key and explicit opt-in.',
        code: 'CONSENT_REQUIRED',
      );
    }

    final mvk = await keyStore.readBytes(_mvkKey);
    if (mvk == null) {
      throw const CryptoFailure(
        'Master vault key missing. Encryption aborted; no plaintext uploaded.',
        code: 'MVK_MISSING',
      );
    }

    final blobId = document.remoteBlobId ?? _uuid.v4();
    final existing = await cloudClient.downloadEncryptedBlob(blobId);
    if (existing != null && existing.revision > document.revision) {
      E2eeCryptoService.zeroize(mvk);
      return BackupUploadResult(
        blobId: blobId,
        opaqueFileName: existing.opaqueFileName,
        syncState: DocumentSyncState.conflictDetected,
        encryptedSizeBytes: existing.encryptedBytes.length,
      );
    }

    final context = EncryptedEnvelopeContext(
      blobId: blobId,
      documentId: document.id,
      revision: document.revision,
    );
    final plaintext = payload.encodeJsonBytes();
    final encrypted = await cryptoService.encrypt(
      plaintext: plaintext,
      key: mvk,
      context: context,
    );

    E2eeCryptoService.zeroize(plaintext);
    E2eeCryptoService.zeroize(mvk);

    final opaqueName = '$blobId.csenc';
    await cloudClient.uploadEncryptedBlob(
      EncryptedRemoteObject(
        opaqueFileName: opaqueName,
        blobId: blobId,
        revision: document.revision,
        encryptedBytes: encrypted,
        uploadedAt: DateTime.now().toUtc(),
      ),
    );

    return BackupUploadResult(
      blobId: blobId,
      opaqueFileName: opaqueName,
      syncState: DocumentSyncState.syncedEncrypted,
      encryptedSizeBytes: encrypted.length,
    );
  }

  /// Downloads, authenticates, and decrypts an encrypted backup blob.
  Future<DocumentBackupPayload> restoreDocumentEncrypted({
    required String blobId,
    required String documentId,
    required int revision,
  }) async {
    final mvk = await keyStore.readBytes(_mvkKey);
    if (mvk == null) {
      throw const CryptoFailure(
        'Master vault key missing. Restore with your recovery key first.',
        code: 'MVK_MISSING',
      );
    }

    final remote = await cloudClient.downloadEncryptedBlob(blobId);
    if (remote == null) {
      E2eeCryptoService.zeroize(mvk);
      throw const CryptoFailure(
        'Encrypted backup blob was not found in cloud storage.',
        code: 'BLOB_NOT_FOUND',
      );
    }

    final plaintext = await cryptoService.decrypt(
      envelopeBytes: remote.encryptedBytes,
      key: mvk,
      context: EncryptedEnvelopeContext(
        blobId: blobId,
        documentId: documentId,
        revision: revision,
      ),
    );
    E2eeCryptoService.zeroize(mvk);

    try {
      return DocumentBackupPayload.decodeJsonBytes(plaintext);
    } finally {
      E2eeCryptoService.zeroize(plaintext);
    }
  }

  /// Explicit cloud-only deletion (never triggered silently by local delete).
  Future<void> deleteCloudBackupExplicitly(String blobId) {
    return cloudClient.deleteEncryptedBlob(blobId);
  }
}

/// In-memory mock Google Drive transport used strictly in automated tests.
class MockCloudDriveClient implements CloudDriveClient {
  final Map<String, EncryptedRemoteObject> objects =
      <String, EncryptedRemoteObject>{};
  bool failNextUpload = false;
  int uploadAttempts = 0;

  @override
  Future<void> uploadEncryptedBlob(EncryptedRemoteObject object) async {
    uploadAttempts++;
    if (failNextUpload) {
      failNextUpload = false;
      throw StateError('Simulated network upload failure');
    }
    objects[object.blobId] = object;
  }

  @override
  Future<EncryptedRemoteObject?> downloadEncryptedBlob(String blobId) async {
    return objects[blobId];
  }

  @override
  Future<void> deleteEncryptedBlob(String blobId) async {
    objects.remove(blobId);
  }

  @override
  Future<List<String>> listBlobIds() async => objects.keys.toList();
}
