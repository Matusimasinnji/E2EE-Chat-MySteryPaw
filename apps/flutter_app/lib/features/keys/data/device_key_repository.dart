import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/dio_factory.dart';
import '../../../security/identity_key_manager.dart';
import '../../../security/group_key_store.dart';
import '../../../security/key_backup_manager.dart';
import '../../../security/key_backup_models.dart';

final identityKeyStoreProvider = Provider<IdentityKeyStore>((ref) {
  final session = ref.watch(sessionControllerProvider);
  if (!session.isAuthenticated || session.user?.id == null) {
    throw const AppError('Please sign in first.');
  }
  return SecureIdentityKeyStore(userId: session.user!.id);
});

final identityKeyManagerProvider = Provider<IdentityKeyManager>((ref) {
  return IdentityKeyManager(store: ref.watch(identityKeyStoreProvider));
});

final groupKeyStoreProvider = Provider<GroupKeyStore>((ref) {
  final session = ref.watch(sessionControllerProvider);
  if (!session.isAuthenticated || session.user?.id == null) {
    throw const AppError('Please sign in first.');
  }
  return SecureGroupKeyStore(userId: session.user!.id);
});

final identityKeyRecordProvider =
    FutureProvider.autoDispose<IdentityKeyRecord?>((ref) {
  return ref.watch(identityKeyManagerProvider).read();
});

final identityKeyringProvider =
    FutureProvider.autoDispose<List<IdentityKeyRecord>>((ref) {
  return ref.watch(identityKeyManagerProvider).readAll();
});

final deviceKeyRepositoryProvider = Provider<DeviceKeyRepository>((ref) {
  return DeviceKeyRepository(
    apiClient: ref.watch(apiClientProvider),
    identityKeyManager: ref.watch(identityKeyManagerProvider),
    keyBackupManager: KeyBackupManager(
      identityKeyManager: ref.watch(identityKeyManagerProvider),
    ),
  );
});

class DeviceKeyRepository {
  const DeviceKeyRepository({
    required ApiClient apiClient,
    required IdentityKeyManager identityKeyManager,
    required KeyBackupManager keyBackupManager,
  })  : _apiClient = apiClient,
        _identityKeyManager = identityKeyManager,
        _keyBackupManager = keyBackupManager;

  final ApiClient _apiClient;
  final IdentityKeyManager _identityKeyManager;
  final KeyBackupManager _keyBackupManager;

  Future<IdentityKeyRecord> generateLocalIdentityKey() {
    return _identityKeyManager.generateAndStore();
  }

  Future<IdentityKeyRecord?> readLocalIdentityKey() {
    return _identityKeyManager.read();
  }

  Future<IdentityKeyRecord> uploadPublicIdentityKey() async {
    final material = await _identityKeyManager.readMaterial();
    final record = material?.record;
    if (material == null || record == null) {
      throw const AppError('Generate local device keys first.');
    }

    final keySignature = await _identityKeyManager.signDeviceKeyUpload(
      material: material,
      deviceId: record.serverDeviceId,
    );
    final response = await _apiClient.postJson(
      '/me/device-keys',
      body: {
        'identityPublicKey': record.identityPublicKey,
        'identityAlgorithm': 'Ed25519',
        'encryptionPublicKey': record.encryptionPublicKey,
        'encryptionAlgorithm': 'X25519',
        'keyId': record.keyId,
        if (record.serverDeviceId?.isNotEmpty == true)
          'deviceId': record.serverDeviceId,
        'publicFingerprint': record.fingerprint,
        'keySignature': keySignature,
        'createdAt': record.createdAt,
      },
    );

    if (!response.ok && record.serverDeviceId != null) {
      final errorMessage = response.error?.message ?? '';
      if (errorMessage.contains('not found') ||
          errorMessage.contains('does not exist') ||
          errorMessage.contains('missing device')) {
        await _identityKeyManager.clearServerDeviceId();
        final retryResponse = await _apiClient.postJson(
          '/me/device-keys',
          body: {
            'identityPublicKey': record.identityPublicKey,
            'identityAlgorithm': 'Ed25519',
            'encryptionPublicKey': record.encryptionPublicKey,
            'encryptionAlgorithm': 'X25519',
            'keyId': record.keyId,
            'publicFingerprint': record.fingerprint,
            'keySignature': await _identityKeyManager.signDeviceKeyUpload(
              material: material,
              deviceId: null,
            ),
            'createdAt': record.createdAt,
          },
        );

        if (!retryResponse.ok) {
          throw retryResponse.error?.toAppError() ??
              const AppError('Unable to upload device public key.');
        }

        final device = retryResponse.data?['device'];
        if (device is! Map<String, dynamic>) {
          throw const AppError('Invalid server response.');
        }

        final deviceId = device['id']?.toString();
        if (deviceId == null || deviceId.isEmpty) {
          throw const AppError('Server did not return device id.');
        }

        return _identityKeyManager.markUploaded(deviceId);
      }
    }

    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to upload device public key.');
    }

    final device = response.data?['device'];
    if (device is! Map<String, dynamic>) {
      throw const AppError('Invalid server response.');
    }

    final deviceId = device['id']?.toString();
    if (deviceId == null || deviceId.isEmpty) {
      throw const AppError('Server did not return device id.');
    }

    return _identityKeyManager.markUploaded(deviceId);
  }

  Future<void> deleteLocalIdentityKey() {
    return _identityKeyManager.delete();
  }

  Future<KeyBackupExport> exportEncryptedKeyBackup(String password) {
    return _keyBackupManager.exportEncryptedBackup(password);
  }

  Future<IdentityKeyRecord> importEncryptedKeyBackup({
    required String backupJson,
    required String password,
    required bool allowOverwrite,
  }) async {
    await _keyBackupManager.importEncryptedBackup(
      backupJson: backupJson,
      password: password,
      allowOverwrite: allowOverwrite,
    );

    // Clear any old serverDeviceId from the imported backup
    // The imported keys should not trust the old deviceId
    await _identityKeyManager.clearServerDeviceId();

    // Upload with the newly cleared keys to get a new deviceId
    return uploadPublicIdentityKey();
  }
}
