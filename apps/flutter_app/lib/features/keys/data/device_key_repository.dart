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
    throw const AppError('请先登录');
  }
  return SecureIdentityKeyStore(userId: session.user!.id);
});

final identityKeyManagerProvider = Provider<IdentityKeyManager>((ref) {
  return IdentityKeyManager(store: ref.watch(identityKeyStoreProvider));
});

final groupKeyStoreProvider = Provider<GroupKeyStore>((ref) {
  final session = ref.watch(sessionControllerProvider);
  if (!session.isAuthenticated || session.user?.id == null) {
    throw const AppError('璇峰厛鐧诲綍');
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
    final record = await _identityKeyManager.read();
    if (record == null) {
      throw const AppError('请先生成本地设备密钥');
    }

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
        'createdAt': record.createdAt,
      },
    );

    // If upload failed with old serverDeviceId, retry without it
    if (!response.ok && record.serverDeviceId != null) {
      final errorMessage = response.error?.message ?? '';
      if (errorMessage.contains('未找到') ||
          errorMessage.contains('不存在') ||
          errorMessage.contains('not found')) {
        // Clear the old serverDeviceId and retry
        await _identityKeyManager.clearServerDeviceId();

        // Retry upload without deviceId
        final retryResponse = await _apiClient.postJson(
          '/me/device-keys',
          body: {
            'identityPublicKey': record.identityPublicKey,
            'identityAlgorithm': 'Ed25519',
            'encryptionPublicKey': record.encryptionPublicKey,
            'encryptionAlgorithm': 'X25519',
            'keyId': record.keyId,
            'publicFingerprint': record.fingerprint,
            'createdAt': record.createdAt,
          },
        );

        if (!retryResponse.ok) {
          throw retryResponse.error?.toAppError() ?? const AppError('无法上传设备公钥');
        }

        final device = retryResponse.data?['device'];
        if (device is! Map<String, dynamic>) {
          throw const AppError('服务器响应格式错误');
        }

        final deviceId = device['id']?.toString();
        if (deviceId == null || deviceId.isEmpty) {
          throw const AppError('服务器未返回 device id');
        }

        return _identityKeyManager.markUploaded(deviceId);
      }
    }

    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法上传设备公钥');
    }

    final device = response.data?['device'];
    if (device is! Map<String, dynamic>) {
      throw const AppError('服务器响应格式错误');
    }

    final deviceId = device['id']?.toString();
    if (deviceId == null || deviceId.isEmpty) {
      throw const AppError('服务器未返回 device id');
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
