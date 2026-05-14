import 'dart:typed_data';

import 'crypto_models.dart';

class CryptoAdapter {
  const CryptoAdapter();

  Future<IdentityKeyPair> generateIdentityKeyPair() {
    throw UnimplementedError('E2EE key generation is not implemented yet.');
  }

  Future<EncryptedMessage> encryptMessage({
    required String plaintext,
    required String conversationId,
    required String senderDeviceId,
    required List<String> recipientPublicKeys,
  }) {
    throw UnimplementedError('E2EE message encryption is not implemented yet.');
  }

  Future<Uint8List> decryptMessage({
    required EncryptedMessage encryptedMessage,
    required String conversationId,
  }) {
    throw UnimplementedError('E2EE message decryption is not implemented yet.');
  }

  Future<EncryptedAttachment> encryptAttachment({
    required Uint8List plaintext,
    required String conversationId,
  }) {
    throw UnimplementedError(
        'E2EE attachment encryption is not implemented yet.');
  }

  Future<Uint8List> decryptAttachment({
    required EncryptedAttachment encryptedAttachment,
    required String conversationId,
  }) {
    throw UnimplementedError(
        'E2EE attachment decryption is not implemented yet.');
  }
}
