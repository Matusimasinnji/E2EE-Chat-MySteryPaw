import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory storage mock for testing (simple implementation)
class InMemorySecureStorage implements SimpleSecureStorage {
  final _store = <String, String>{};

  @override
  Future<void> write({required String key, required String value}) async {
    _store[key] = value;
  }

  @override
  Future<String?> read({required String key}) async {
    return _store[key];
  }

  @override
  Future<void> delete({required String key}) async {
    _store.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _store.clear();
  }

  @override
  Future<Map<String, String>> readAll() async {
    return Map.from(_store);
  }

  @override
  Future<bool> containsKey({required String key}) async {
    return _store.containsKey(key);
  }
}

void main() {
  group('SecureIdentityKeyStore with userId isolation', () {
    test('keys are isolated by userId namespace', () async {
      final storage = InMemorySecureStorage();

      // Store A generates a key with userId 'user_a'
      final storeA =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_a');
      final recordA = IdentityKeyRecord(
        keyId: 'key_1',
        identityPublicKey: 'ed25519:public_a',
        encryptionPublicKey: 'x25519:public_a',
        fingerprint: 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55',
        createdAt: 1000,
      );

      await storeA.write(
        ed25519PrivateKey: 'ed_private_a',
        x25519PrivateKey: 'x_private_a',
        record: recordA,
      );

      // Store B uses the same storage but different userId 'user_b'
      final storeB =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_b');
      final recordB = IdentityKeyRecord(
        keyId: 'key_2',
        identityPublicKey: 'ed25519:public_b',
        encryptionPublicKey: 'x25519:public_b',
        fingerprint: 'BB:CC:DD:EE:FF:00:11:22:33:44:55:66',
        createdAt: 2000,
      );

      await storeB.write(
        ed25519PrivateKey: 'ed_private_b',
        x25519PrivateKey: 'x_private_b',
        record: recordB,
      );

      // Verify User A cannot read User B's keys
      final readByA = await storeA.read();
      expect(readByA?.keyId, 'key_1');
      expect(readByA?.identityPublicKey, 'ed25519:public_a');

      // Verify User B cannot read User A's keys
      final readByB = await storeB.read();
      expect(readByB?.keyId, 'key_2');
      expect(readByB?.identityPublicKey, 'ed25519:public_b');
    });

    test('different users have independent active key states', () async {
      final storage = InMemorySecureStorage();
      final storeA =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_a');
      final storeB =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_b');

      // User A has two keys, second is active
      final recordA1 = IdentityKeyRecord(
        keyId: 'key_a_1',
        identityPublicKey: 'ed25519:a1',
        encryptionPublicKey: 'x25519:a1',
        fingerprint: 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55',
        createdAt: 1000,
      );
      final recordA2 = IdentityKeyRecord(
        keyId: 'key_a_2',
        identityPublicKey: 'ed25519:a2',
        encryptionPublicKey: 'x25519:a2',
        fingerprint: 'BB:CC:DD:EE:FF:00:11:22:33:44:55:66',
        createdAt: 2000,
      );

      await storeA.write(
        ed25519PrivateKey: 'ed_a1',
        x25519PrivateKey: 'x_a1',
        record: recordA1,
      );
      await storeA.write(
        ed25519PrivateKey: 'ed_a2',
        x25519PrivateKey: 'x_a2',
        record: recordA2,
      );

      // User B has a different active key
      final recordB = IdentityKeyRecord(
        keyId: 'key_b_1',
        identityPublicKey: 'ed25519:b1',
        encryptionPublicKey: 'x25519:b1',
        fingerprint: 'CC:DD:EE:FF:00:11:22:33:44:55:66:77',
        createdAt: 3000,
      );

      await storeB.write(
        ed25519PrivateKey: 'ed_b1',
        x25519PrivateKey: 'x_b1',
        record: recordB,
      );

      // Verify active keys are independent
      final activeA = await storeA.read();
      final activeB = await storeB.read();

      expect(activeA?.keyId, 'key_a_2');
      expect(activeB?.keyId, 'key_b_1');
    });

    test('updating serverDeviceId only affects current user', () async {
      final storage = InMemorySecureStorage();
      final storeA =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_a');
      final storeB =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_b');

      final recordA = IdentityKeyRecord(
        keyId: 'key_a',
        identityPublicKey: 'ed25519:a',
        encryptionPublicKey: 'x25519:a',
        fingerprint: 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55',
        createdAt: 1000,
      );

      final recordB = IdentityKeyRecord(
        keyId: 'key_b',
        identityPublicKey: 'ed25519:b',
        encryptionPublicKey: 'x25519:b',
        fingerprint: 'BB:CC:DD:EE:FF:00:11:22:33:44:55:66',
        createdAt: 2000,
      );

      await storeA.write(
        ed25519PrivateKey: 'ed_a',
        x25519PrivateKey: 'x_a',
        record: recordA,
      );

      await storeB.write(
        ed25519PrivateKey: 'ed_b',
        x25519PrivateKey: 'x_b',
        record: recordB,
      );

      // Update serverDeviceId for User A
      await storeA.updateServerDeviceId('device_a_1');

      // Verify User A has the updated deviceId
      final readA = await storeA.read();
      expect(readA?.serverDeviceId, 'device_a_1');

      // Verify User B's deviceId is not affected
      final readB = await storeB.read();
      expect(readB?.serverDeviceId, isNull);
    });

    test('account switch does not leak previous account keys', () async {
      final storage = InMemorySecureStorage();

      // Account A generates a key
      final storeA =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_a');
      final recordA = IdentityKeyRecord(
        keyId: 'key_a',
        identityPublicKey: 'ed25519:a',
        encryptionPublicKey: 'x25519:a',
        fingerprint: 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55',
        createdAt: 1000,
      );

      await storeA.write(
        ed25519PrivateKey: 'ed_a',
        x25519PrivateKey: 'x_a',
        record: recordA,
      );

      // Switch to Account B
      final storeB =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_b');
      
      // Account B should not see Account A's key
      final readByB = await storeB.read();
      expect(readByB, isNull);

      // Account B generates its own key
      final recordB = IdentityKeyRecord(
        keyId: 'key_b',
        identityPublicKey: 'ed25519:b',
        encryptionPublicKey: 'x25519:b',
        fingerprint: 'BB:CC:DD:EE:FF:00:11:22:33:44:55:66',
        createdAt: 2000,
      );

      await storeB.write(
        ed25519PrivateKey: 'ed_b',
        x25519PrivateKey: 'x_b',
        record: recordB,
      );

      // Switch back to Account A
      final storeA2 =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_a');
      
      // Account A should still see its own key
      final readByA2 = await storeA2.read();
      expect(readByA2?.keyId, 'key_a');
      expect(readByA2?.identityPublicKey, 'ed25519:a');
    });

    test('clearServerDeviceId only affects current account', () async {
      final storage = InMemorySecureStorage();
      final storeA =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_a');
      final storeB =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_b');

      final recordA = IdentityKeyRecord(
        keyId: 'key_a',
        identityPublicKey: 'ed25519:a',
        encryptionPublicKey: 'x25519:a',
        fingerprint: 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55',
        createdAt: 1000,
        serverDeviceId: 'device_a_1',
      );

      final recordB = IdentityKeyRecord(
        keyId: 'key_b',
        identityPublicKey: 'ed25519:b',
        encryptionPublicKey: 'x25519:b',
        fingerprint: 'BB:CC:DD:EE:FF:00:11:22:33:44:55:66',
        createdAt: 2000,
        serverDeviceId: 'device_b_1',
      );

      await storeA.write(
        ed25519PrivateKey: 'ed_a',
        x25519PrivateKey: 'x_a',
        record: recordA,
      );

      await storeB.write(
        ed25519PrivateKey: 'ed_b',
        x25519PrivateKey: 'x_b',
        record: recordB,
      );

      // Clear deviceId for User A
      await storeA.updateServerDeviceId('');

      // Verify User A's deviceId is cleared
      var readA = await storeA.read();
      expect(readA?.serverDeviceId, '');

      // Verify User B's deviceId is NOT affected
      var readB = await storeB.read();
      expect(readB?.serverDeviceId, 'device_b_1');
    });

    test('legacy key migration only happens once per user', () async {
      final storage = InMemorySecureStorage();
      
      // Simulate legacy key in global storage
      await storage.write(
        key: 'e2ee.identity.ed25519.publicKey',
        value: 'ed25519:legacy',
      );
      await storage.write(
        key: 'e2ee.identity.x25519.publicKey',
        value: 'x25519:legacy',
      );
      await storage.write(
        key: 'e2ee.identity.ed25519.privateKey',
        value: 'ed_private_legacy',
      );
      await storage.write(
        key: 'e2ee.identity.x25519.privateKey',
        value: 'x_private_legacy',
      );
      await storage.write(key: 'e2ee.identity.createdAt', value: '1000');

      // User A reads and should trigger migration
      final storeA =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_a');
      final readA = await storeA.read();
      expect(readA, isNotNull);
      expect(readA?.identityPublicKey, 'ed25519:legacy');

      // User B should NOT see the migrated key
      final storeB =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_b');
      final readB = await storeB.read();
      expect(readB, isNull);
    });

    test('writeAll with keyring import replaces existing keys', () async {
      final storage = InMemorySecureStorage();
      final store =
          SecureIdentityKeyStore(simpleStorage: storage, userId: 'user_a');

      // Store initial key
      final record1 = IdentityKeyRecord(
        keyId: 'key_1',
        identityPublicKey: 'ed25519:1',
        encryptionPublicKey: 'x25519:1',
        fingerprint: 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55',
        createdAt: 1000,
      );

      await store.write(
        ed25519PrivateKey: 'ed_1',
        x25519PrivateKey: 'x_1',
        record: record1,
      );

      // Import new keyring
      final importedMaterials = [
        IdentityKeyMaterial(
          record: IdentityKeyRecord(
            keyId: 'key_2',
            identityPublicKey: 'ed25519:2',
            encryptionPublicKey: 'x25519:2',
            fingerprint: 'BB:CC:DD:EE:FF:00:11:22:33:44:55:66',
            createdAt: 2000,
          ),
          ed25519PrivateKey: 'ed_2',
          x25519PrivateKey: 'x_2',
        ),
        IdentityKeyRecord(
          keyId: 'key_3',
          identityPublicKey: 'ed25519:3',
          encryptionPublicKey: 'x25519:3',
          fingerprint: 'CC:DD:EE:FF:00:11:22:33:44:55:66:77',
          createdAt: 3000,
        ) as dynamic,
      ];

      await store.writeAll(
        materials: importedMaterials
            .whereType<IdentityKeyMaterial>()
            .toList(growable: false),
        activeKeyId: 'key_2',
        replaceExisting: true,
      );

      // Verify old key is gone
      final allKeys = await store.readAll();
      expect(allKeys.length, 1);
      expect(allKeys.first.keyId, 'key_2');
    });
  });
}

