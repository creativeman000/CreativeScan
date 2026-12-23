import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:creative_scan/core/errors/app_failure.dart';
import 'package:creative_scan/core/security/e2ee_crypto_service.dart';
import 'package:creative_scan/core/security/recovery_key_service.dart';
import 'package:creative_scan/core/security/secure_key_store.dart';
import 'package:creative_scan/domain/entities/document_record.dart';
import 'package:creative_scan/domain/entities/privacy_settings.dart';
import 'package:creative_scan/features/cloud/data/encrypted_cloud_backup_service.dart';

void main() {
  late E2eeCryptoService crypto;
  late RecoveryKeyService recovery;
  late InMemorySecureKeyStore keyStore;
  late MockCloudDriveClient drive;
  late EncryptedCloudBackupService backup;

  setUp(() {
    crypto = E2eeCryptoService();
    recovery = RecoveryKeyService();
    keyStore = InMemorySecureKeyStore();
    drive = MockCloudDriveClient();
    backup = EncryptedCloudBackupService(
      cryptoService: crypto,
      recoveryKeyService: recovery,
      keyStore: keyStore,
      cloudClient: drive,
    );
  });

  group('E2eeCryptoService (AES-256-GCM / CSB1)', () {
    test(
      'round-trips plaintext with unique random nonces per encryption',
      () async {
        final key = await crypto.generateKey256();
        final plaintext = Uint8List.fromList(
          utf8.encode('Top secret passport PDF'),
        );
        const ctx = EncryptedEnvelopeContext(
          blobId: 'blob-1',
          documentId: 'doc-1',
          revision: 1,
        );

        final env1 = await crypto.encrypt(
          plaintext: plaintext,
          key: key,
          context: ctx,
        );
        final env2 = await crypto.encrypt(
          plaintext: plaintext,
          key: key,
          context: ctx,
        );

        expect(env1, isNot(equals(env2))); // Unique 96-bit nonce guaranteed
        final decrypted = await crypto.decrypt(
          envelopeBytes: env1,
          key: key,
          context: ctx,
        );
        expect(utf8.decode(decrypted), 'Top secret passport PDF');
      },
    );

    test(
      'rejects wrong key safely without returning partial plaintext',
      () async {
        final keyA = await crypto.generateKey256();
        final keyB = await crypto.generateKey256();
        final plaintext = Uint8List.fromList(utf8.encode('Private OCR text'));
        const ctx = EncryptedEnvelopeContext(
          blobId: 'blob-2',
          documentId: 'doc-2',
          revision: 1,
        );

        final env = await crypto.encrypt(
          plaintext: plaintext,
          key: keyA,
          context: ctx,
        );

        await expectLater(
          crypto.decrypt(envelopeBytes: env, key: keyB, context: ctx),
          throwsA(isA<CryptoFailure>()),
        );
      },
    );

    test('rejects tampered ciphertext and mismatched AAD context', () async {
      final key = await crypto.generateKey256();
      final plaintext = Uint8List.fromList(utf8.encode('Invoice #99102'));
      const ctx = EncryptedEnvelopeContext(
        blobId: 'blob-3',
        documentId: 'doc-3',
        revision: 1,
      );

      final env = await crypto.encrypt(
        plaintext: plaintext,
        key: key,
        context: ctx,
      );
      final tampered = Uint8List.fromList(env);
      tampered[tampered.length - 1] ^= 0xFF;

      await expectLater(
        crypto.decrypt(envelopeBytes: tampered, key: key, context: ctx),
        throwsA(isA<CryptoFailure>()),
      );

      const wrongCtx = EncryptedEnvelopeContext(
        blobId: 'blob-3',
        documentId: 'doc-other',
        revision: 1,
      );
      await expectLater(
        crypto.decrypt(envelopeBytes: env, key: key, context: wrongCtx),
        throwsA(isA<CryptoFailure>()),
      );
    });
  });

  group('EncryptedCloudBackupService privacy & recovery guarantees', () {
    final now = DateTime.utc(2026, 12, 19);
    final doc = DocumentRecord(
      id: 'doc-vault-1',
      title: 'Confidential Tax Return 2026',
      pageCount: 1,
      fileSizeBytes: 512,
      revision: 1,
      createdAt: now,
      updatedAt: now,
    );
    const payload = DocumentBackupPayload(
      documentId: 'doc-vault-1',
      title: 'Confidential Tax Return 2026',
      revision: 1,
      pageBytesBase64: <String>['cGFnZTE='],
      extractedOcrText: 'PAN ABCDE1234F Private Income Statement',
    );

    test(
      'refuses upload before recovery key verification and consent',
      () async {
        await expectLater(
          backup.uploadDocumentEncrypted(
            document: doc,
            payload: payload,
            privacySettings: const PrivacySettings(),
          ),
          throwsA(isA<PrivacyConsentRequiredFailure>()),
        );
        expect(drive.uploadAttempts, 0);
      },
    );

    test(
      'uploaded blob contains zero plaintext title, OCR, or filename leak',
      () async {
        await backup.initializeVaultAndCreateRecoveryKey();
        const consent = PrivacySettings(
          recoveryKeyVerified: true,
          cloudBackupEnabled: true,
        );

        final result = await backup.uploadDocumentEncrypted(
          document: doc,
          payload: payload,
          privacySettings: consent,
        );

        final stored = drive.objects[result.blobId]!;
        expect(stored.opaqueFileName, isNot(contains('Confidential')));
        expect(stored.opaqueFileName, isNot(contains('Tax')));
        expect(stored.opaqueFileName, endsWith('.csenc'));

        final rawText = latin1.decode(stored.encryptedBytes);
        expect(rawText, isNot(contains('Confidential Tax Return')));
        expect(rawText, isNot(contains('ABCDE1234F')));
        expect(rawText, isNot(contains('Private Income Statement')));
      },
    );

    test(
      'restores encrypted backup on a fresh device using Recovery Key',
      () async {
        final recoveryKey = await backup.initializeVaultAndCreateRecoveryKey();
        final vaultWrap = await backup.createEncryptedVaultKeyBackup(
          recoveryKey,
        );

        const consent = PrivacySettings(
          recoveryKeyVerified: true,
          cloudBackupEnabled: true,
        );
        final uploaded = await backup.uploadDocumentEncrypted(
          document: doc,
          payload: payload,
          privacySettings: consent,
        );

        // Simulate a brand-new device with empty key store
        final newDeviceKeyStore = InMemorySecureKeyStore();
        final newDeviceBackup = EncryptedCloudBackupService(
          cryptoService: E2eeCryptoService(),
          recoveryKeyService: RecoveryKeyService(),
          keyStore: newDeviceKeyStore,
          cloudClient: drive,
        );

        await newDeviceBackup.restoreVaultWithRecoveryKey(
          formattedRecoveryKey: recoveryKey,
          vaultWrapPacket: vaultWrap.encryptedBytes,
        );

        final restored = await newDeviceBackup.restoreDocumentEncrypted(
          blobId: uploaded.blobId,
          documentId: doc.id,
          revision: doc.revision,
        );
        expect(restored.title, doc.title);
        expect(restored.extractedOcrText, payload.extractedOcrText);
      },
    );

    test(
      'failed upload does not throw partial state or corrupt cloud copy',
      () async {
        await backup.initializeVaultAndCreateRecoveryKey();
        drive.failNextUpload = true;

        await expectLater(
          backup.uploadDocumentEncrypted(
            document: doc,
            payload: payload,
            privacySettings: const PrivacySettings(
              recoveryKeyVerified: true,
              cloudBackupEnabled: true,
            ),
          ),
          throwsA(isA<StateError>()),
        );
        expect(drive.objects, isEmpty);
      },
    );

    test(
      'detects revision conflict without overwriting newer cloud revision',
      () async {
        await backup.initializeVaultAndCreateRecoveryKey();
        const consent = PrivacySettings(
          recoveryKeyVerified: true,
          cloudBackupEnabled: true,
        );

        final v2Doc = DocumentRecord(
          id: doc.id,
          title: doc.title,
          pageCount: 1,
          fileSizeBytes: 512,
          revision: 2,
          remoteBlobId: 'shared-blob-id',
          createdAt: now,
          updatedAt: now,
        );
        await backup.uploadDocumentEncrypted(
          document: v2Doc,
          payload: payload,
          privacySettings: consent,
        );

        final staleDoc = DocumentRecord(
          id: doc.id,
          title: doc.title,
          pageCount: 1,
          fileSizeBytes: 512,
          revision: 1,
          remoteBlobId: 'shared-blob-id',
          createdAt: now,
          updatedAt: now,
        );
        final conflict = await backup.uploadDocumentEncrypted(
          document: staleDoc,
          payload: payload,
          privacySettings: consent,
        );

        expect(conflict.syncState, DocumentSyncState.conflictDetected);
        expect(drive.objects['shared-blob-id']!.revision, 2);
      },
    );
  });
}
