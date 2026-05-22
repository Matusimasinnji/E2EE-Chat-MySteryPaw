import 'package:flutter_app/core/network/api_client.dart';
import 'package:flutter_app/core/network/api_response.dart';
import 'package:flutter_app/core/network/service_connectivity.dart';
import 'package:flutter_app/features/conversations/data/conversation_cache_repository.dart';
import 'package:flutter_app/features/conversations/data/conversation_repository.dart';
import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async =>
      _store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
      return;
    }
    _store[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    _store.remove(key);
  }
}

class FakeApiClient implements ApiClient {
  FakeApiClient(this._responses);

  final Map<String, ApiEnvelope<Map<String, dynamic>>> _responses;

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> getJson(String path) async {
    return _responses[path] ?? const ApiEnvelope.success(<String, dynamic>{});
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> postJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return _responses[path] ?? const ApiEnvelope.success(<String, dynamic>{});
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> patchJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return _responses[path] ?? const ApiEnvelope.success(<String, dynamic>{});
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> deleteJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return _responses[path] ?? const ApiEnvelope.success(<String, dynamic>{});
  }
}

class NoopIdentityKeyStore implements IdentityKeyStore {
  @override
  Future<void> bindLegacyKeyToUser() async {}

  @override
  Future<void> delete() async {}

  @override
  Future<void> deleteKey(String keyId) async {}

  @override
  Future<void> deleteLegacyKeyWithoutBinding() async {}

  @override
  Future<IdentityKeyRecord?> detectLegacyKey() async => null;

  @override
  Future<IdentityKeyRecord?> read() async => null;

  @override
  Future<List<IdentityKeyRecord>> readAll() async => const [];

  @override
  Future<List<IdentityKeyMaterial>> readAllMaterials() async => const [];

  @override
  Future<IdentityKeyMaterial?> readMaterial() async => null;

  @override
  Future<IdentityKeyMaterial?> readMaterialByKeyId(String keyId) async => null;

  @override
  Future<void> updateServerDeviceId(String serverDeviceId) async {}

  @override
  Future<void> write({
    required String ed25519PrivateKey,
    required String x25519PrivateKey,
    required IdentityKeyRecord record,
    bool setActive = true,
  }) async {}

  @override
  Future<void> writeAll({
    required List<IdentityKeyMaterial> materials,
    required String activeKeyId,
    String? serverDeviceId,
    bool replaceExisting = true,
  }) async {}
}

class AlwaysInvalidSignatureIdentityKeyManager extends IdentityKeyManager {
  AlwaysInvalidSignatureIdentityKeyManager()
      : super(store: NoopIdentityKeyStore());

  @override
  Future<bool> verifyDeviceKeySignature({
    required String keyId,
    required String? deviceId,
    required String identityPublicKey,
    required String encryptionPublicKey,
    required String identityAlgorithm,
    required String encryptionAlgorithm,
    required int createdAt,
    required String keySignature,
    required String publicFingerprint,
  }) async {
    return false;
  }
}

void main() {
  test('invalid keySignature devices are filtered out and not used', () async {
    final repository = ConversationRepository(
      apiClient: FakeApiClient({
        '/conversations/conv_1/member-keys': const ApiEnvelope.success({
          'members': [
            {
              'userId': 'bob_user',
              'displayName': 'Bob',
              'devices': [
                {
                  'keyId': 'key_bob_1',
                  'deviceId': 'bob_device',
                  'identityPublicKey': 'ed25519:bob',
                  'identityAlgorithm': 'Ed25519',
                  'encryptionPublicKey': 'x25519:bob',
                  'encryptionAlgorithm': 'X25519',
                  'publicFingerprint': 'AA:BB',
                  'keySignature': 'invalid-signature',
                  'createdAt': 1700000000000,
                  'isActive': true,
                }
              ],
              'role': 'member',
            }
          ]
        })
      }),
      cache: ConversationCacheRepository(
        storage: InMemoryFlutterSecureStorage(),
      ),
      userId: 'alice_user',
      connectivity: ServiceConnectivityController(),
      identityKeyManager: AlwaysInvalidSignatureIdentityKeyManager(),
    );

    final members = await repository.listMemberKeys('conv_1');
    expect(members, hasLength(1));
    expect(members.first.devices, isEmpty);
  });
}

