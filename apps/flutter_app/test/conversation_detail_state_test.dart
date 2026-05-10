import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_app/features/conversations/presentation/conversation_detail_page.dart';
import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const recipientDevice = DevicePublicKeys(
    keyId: 'key_bob',
    deviceId: 'bob_device',
    identityPublicKey: 'ed25519:bob',
    identityAlgorithm: 'Ed25519',
    encryptionPublicKey: 'x25519:bob',
    encryptionAlgorithm: 'X25519',
    publicFingerprint: 'CC:DD',
  );

  const localRecord = IdentityKeyRecord(
    keyId: 'key_alice',
    identityPublicKey: 'ed25519:alice',
    encryptionPublicKey: 'x25519:alice',
    fingerprint: 'AA:BB',
    createdAt: 1,
    serverDeviceId: 'alice_device',
  );

  test('send button is disabled when local device keys are missing', () {
    expect(
      canSendEncryptedMessage(
        currentUserId: 'alice_user',
        localRecord: null,
        recipientDevice: recipientDevice,
        recipientUserId: 'bob_user',
        sending: false,
      ),
      isFalse,
    );
  });

  test('send button is disabled when peer public keys are missing', () {
    expect(
      canSendEncryptedMessage(
        currentUserId: 'alice_user',
        localRecord: localRecord,
        recipientDevice: null,
        recipientUserId: null,
        sending: false,
      ),
      isFalse,
    );
  });

  test('send button is enabled when both devices have public keys', () {
    expect(
      canSendEncryptedMessage(
        currentUserId: 'alice_user',
        localRecord: localRecord,
        recipientDevice: recipientDevice,
        recipientUserId: 'bob_user',
        sending: false,
      ),
      isTrue,
    );
  });
}
