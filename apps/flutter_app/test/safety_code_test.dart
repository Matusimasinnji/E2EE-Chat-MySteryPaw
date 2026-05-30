import 'package:flutter_app/security/safety_code.dart';
import 'package:flutter_app/security/safety_verification_store.dart';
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

void main() {
  group('SafetyCode.generate', () {
    test('is insensitive to participant order', () {
      final first = SafetyCode.generate(
        myUserId: 'user_b',
        peerUserId: 'user_a',
        myIdentityPublicKey: 'identity_key_b',
        peerIdentityPublicKey: 'identity_key_a',
      );
      final second = SafetyCode.generate(
        myUserId: 'user_a',
        peerUserId: 'user_b',
        myIdentityPublicKey: 'identity_key_a',
        peerIdentityPublicKey: 'identity_key_b',
      );

      expect(second.rawHashHex, first.rawHashHex);
      expect(second.displayCode, first.displayCode);
      expect(second.shortFingerprint, first.shortFingerprint);
      expect(first.displayCode.replaceAll(' ', ''), hasLength(60));
    });

    test('changes when peer identity key changes', () {
      final original = SafetyCode.generate(
        myUserId: 'user_a',
        peerUserId: 'user_b',
        myIdentityPublicKey: 'identity_key_a',
        peerIdentityPublicKey: 'identity_key_b',
      );
      final rotated = SafetyCode.generate(
        myUserId: 'user_a',
        peerUserId: 'user_b',
        myIdentityPublicKey: 'identity_key_a',
        peerIdentityPublicKey: 'identity_key_b_rotated',
      );

      expect(rotated.rawHashHex, isNot(original.rawHashHex));
      expect(rotated.displayCode, isNot(original.displayCode));
    });
  });

  group('SafetyVerificationStore', () {
    test('detects missing, verified, changed, and deleted state', () async {
      final store = SafetyVerificationStore(
        storage: InMemoryFlutterSecureStorage(),
      );

      expect(
        await store.isStillVerified(
          myUserId: 'me',
          peerUserId: 'peer',
          peerKeyId: 'peer_key_1',
          peerFingerprint: 'AA:BB',
          safetyCodeHash: 'hash_1',
        ),
        SafetyVerificationStatus.missing,
      );

      await store.write(
        myUserId: 'me',
        record: SafetyVerificationRecord(
          peerUserId: 'peer',
          peerKeyId: 'peer_key_1',
          peerFingerprint: 'AA:BB',
          safetyCodeHash: 'hash_1',
          verifiedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        ),
      );

      expect(
        await store.isStillVerified(
          myUserId: 'me',
          peerUserId: 'peer',
          peerKeyId: 'peer_key_1',
          peerFingerprint: 'AA:BB',
          safetyCodeHash: 'hash_1',
        ),
        SafetyVerificationStatus.verified,
      );
      expect(
        await store.isStillVerified(
          myUserId: 'me',
          peerUserId: 'peer',
          peerKeyId: 'peer_key_2',
          peerFingerprint: 'AA:BB',
          safetyCodeHash: 'hash_1',
        ),
        SafetyVerificationStatus.changed,
      );
      expect(
        await store.isStillVerified(
          myUserId: 'me',
          peerUserId: 'peer',
          peerKeyId: 'peer_key_1',
          peerFingerprint: 'CC:DD',
          safetyCodeHash: 'hash_1',
        ),
        SafetyVerificationStatus.changed,
      );
      expect(
        await store.isStillVerified(
          myUserId: 'me',
          peerUserId: 'peer',
          peerKeyId: 'peer_key_1',
          peerFingerprint: 'AA:BB',
          safetyCodeHash: 'hash_2',
        ),
        SafetyVerificationStatus.changed,
      );

      await store.delete(myUserId: 'me', peerUserId: 'peer');
      expect(
        await store.isStillVerified(
          myUserId: 'me',
          peerUserId: 'peer',
          peerKeyId: 'peer_key_1',
          peerFingerprint: 'AA:BB',
          safetyCodeHash: 'hash_1',
        ),
        SafetyVerificationStatus.missing,
      );
    });
  });
}
