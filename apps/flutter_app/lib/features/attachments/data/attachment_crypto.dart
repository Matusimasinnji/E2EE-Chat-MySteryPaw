import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as digest;
import 'package:cryptography/cryptography.dart';

class EncryptedAttachment {
  const EncryptedAttachment({
    required this.ciphertext,
    required this.fileKey,
    required this.fileNonce,
    required this.ciphertextSha256,
    required this.originalSize,
    required this.paddedSize,
  });

  final Uint8List ciphertext;
  final String fileKey;
  final String fileNonce;
  final String ciphertextSha256;
  final int originalSize;
  final int paddedSize;
}

class EncryptedAttachmentPayload {
  const EncryptedAttachmentPayload({
    required this.ciphertext,
    required this.fileKey,
    required this.fileNonce,
    required this.ciphertextSha256,
    required this.originalSize,
  });

  final Uint8List ciphertext;
  final String fileKey;
  final String fileNonce;
  final String ciphertextSha256;
  final int originalSize;
}

final _attachmentCipher = Chacha20.poly1305Aead();
final _secureRandom = Random.secure();

int calculatePaddedSize(int originalSize) {
  const buckets = <int>[
    64 * 1024,
    128 * 1024,
    256 * 1024,
    512 * 1024,
    1024 * 1024,
    2 * 1024 * 1024,
    4 * 1024 * 1024,
    8 * 1024 * 1024,
    16 * 1024 * 1024,
    32 * 1024 * 1024,
    64 * 1024 * 1024,
  ];
  for (final bucket in buckets) {
    if (originalSize <= bucket) return bucket;
  }
  if (originalSize > 100 * 1024 * 1024) {
    return 100 * 1024 * 1024;
  }
  const oneMb = 1024 * 1024;
  return ((originalSize + oneMb - 1) ~/ oneMb) * oneMb;
}

Uint8List addRandomPadding(Uint8List bytes, int paddedSize) {
  if (paddedSize < bytes.length) {
    throw StateError('Padded size cannot be smaller than original size.');
  }
  final padded = Uint8List(paddedSize);
  padded.setRange(0, bytes.length, bytes);
  for (var index = bytes.length; index < paddedSize; index += 1) {
    padded[index] = _secureRandom.nextInt(256);
  }
  return padded;
}

Uint8List removePadding(Uint8List paddedBytes, int originalSize) {
  if (originalSize < 0 || originalSize > paddedBytes.length) {
    throw StateError('Invalid original attachment size.');
  }
  return Uint8List.fromList(paddedBytes.sublist(0, originalSize));
}

Future<EncryptedAttachment> encryptAttachment(Uint8List bytes) async {
  final originalSize = bytes.length;
  final paddedSize = calculatePaddedSize(originalSize);
  final paddedBytes = addRandomPadding(bytes, paddedSize);
  final keyBytes = Uint8List.fromList(
    List<int>.generate(32, (_) => _secureRandom.nextInt(256)),
  );
  final nonce = _attachmentCipher.newNonce();
  final secretBox = await _attachmentCipher.encrypt(
    paddedBytes,
    secretKey: SecretKey(keyBytes),
    nonce: nonce,
  );
  final ciphertext = Uint8List.fromList([
    ...secretBox.cipherText,
    ...secretBox.mac.bytes,
  ]);
  return EncryptedAttachment(
    ciphertext: ciphertext,
    fileKey: _base64UrlNoPadding(keyBytes),
    fileNonce: _base64UrlNoPadding(nonce),
    ciphertextSha256: digest.sha256.convert(ciphertext).toString(),
    originalSize: originalSize,
    paddedSize: paddedSize,
  );
}

Future<Uint8List> decryptAttachment(EncryptedAttachmentPayload payload) async {
  final actualHash = digest.sha256.convert(payload.ciphertext).toString();
  if (actualHash.toLowerCase() != payload.ciphertextSha256.toLowerCase()) {
    throw StateError('Attachment integrity check failed.');
  }
  final ciphertextWithMac = payload.ciphertext;
  final macLength = _attachmentCipher.macAlgorithm.macLength;
  if (ciphertextWithMac.length <= macLength) {
    throw StateError('Invalid encrypted attachment payload.');
  }
  final macStart = ciphertextWithMac.length - macLength;
  final paddedBytes = await _attachmentCipher.decrypt(
    SecretBox(
      ciphertextWithMac.sublist(0, macStart),
      nonce: _base64UrlDecode(payload.fileNonce),
      mac: Mac(ciphertextWithMac.sublist(macStart)),
    ),
    secretKey: SecretKey(_base64UrlDecode(payload.fileKey)),
  );
  return removePadding(Uint8List.fromList(paddedBytes), payload.originalSize);
}

String _base64UrlNoPadding(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

Uint8List _base64UrlDecode(String value) =>
    Uint8List.fromList(base64Url.decode(base64Url.normalize(value)));
