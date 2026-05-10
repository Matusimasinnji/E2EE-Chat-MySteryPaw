import 'dart:typed_data';

class IdentityKeyPair {
  const IdentityKeyPair({
    required this.publicKey,
    required this.privateKeyHandle,
  });

  final String publicKey;
  final String privateKeyHandle;
}

class EncryptedMessage {
  const EncryptedMessage({
    required this.ciphertext,
    required this.nonce,
    required this.headerJson,
  });

  final String ciphertext;
  final String nonce;
  final String headerJson;
}

class EncryptedAttachment {
  const EncryptedAttachment({
    required this.bytes,
    required this.nonce,
    required this.headerJson,
    required this.ciphertextSha256,
  });

  final Uint8List bytes;
  final String nonce;
  final String headerJson;
  final String ciphertextSha256;
}
