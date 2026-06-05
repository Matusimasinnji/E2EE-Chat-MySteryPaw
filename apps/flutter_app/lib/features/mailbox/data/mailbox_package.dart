import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/auth/session_state.dart';
import '../../../security/identity_key_manager.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../keys/data/device_key_repository.dart';

final mailboxPackageServiceProvider = Provider<MailboxPackageService>((ref) {
  return MailboxPackageService(
    cache: ref.watch(conversationCacheRepositoryProvider),
    identityKeyManager: ref.watch(identityKeyManagerProvider),
  );
});

class MailboxPackageService {
  MailboxPackageService({
    ConversationCacheRepository? cache,
    FlutterSecureStorage? storage,
    IdentityKeyManager? identityKeyManager,
  })  : _cache = cache ?? ConversationCacheRepository(),
        _storage = storage ?? const FlutterSecureStorage(),
        _identityKeyManager = identityKeyManager ?? IdentityKeyManager();

  static const attachmentContentType = 'application/vnd.e2ee.mail-package+json';
  static const attachmentExtension = '.e2eepkg';
  static const publicKeyPackageType = 'e2ee.mailbox.public-key-package';
  static const publicKeyPackageExtension = '.e2eepub';
  static const currentPackageVersion = 4;
  static const _processedPrefix = 'mailbox.package.processed.';
  static const _devKeyText = 'mailbox-local-development-key-v1';
  static const _mailPackageKeySalt = 'e2ee-chat-mail-package-v4';

  final ConversationCacheRepository _cache;
  final FlutterSecureStorage _storage;
  final IdentityKeyManager _identityKeyManager;
  final _cipher = Chacha20.poly1305Aead();
  final _keyExchange = X25519();
  final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final _random = Random.secure();

  Future<MailboxPackageBuildResult> buildChatMessagePackage({
    required String message,
    required String sender,
    required int sequence,
    required String recipientPublicKeyPackageJson,
    required IdentityKeyMaterial senderKeyMaterial,
    String? senderPublicKeyPackageJson,
  }) async {
    return _buildV4Package(
      packageIdPrefix: 'pkg',
      sender: sender,
      recipientPublicKeyPackageJson: recipientPublicKeyPackageJson,
      senderKeyMaterial: senderKeyMaterial,
      inner: {
        'message': message,
        'sender': sender,
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
        'fileType': 'chatMessage',
        'sequence': sequence,
        if (senderPublicKeyPackageJson != null)
          'senderPublicKeyPackage': senderPublicKeyPackageJson,
      },
    );
  }

  Future<MailboxPackageBuildResult> buildKeyTransferPackage({
    required String sender,
    required String senderPublicKeyPackageJson,
    required String recipientPublicKeyPackageJson,
    required IdentityKeyMaterial senderKeyMaterial,
  }) async {
    return _buildV4Package(
      packageIdPrefix: 'key',
      sender: sender,
      recipientPublicKeyPackageJson: recipientPublicKeyPackageJson,
      senderKeyMaterial: senderKeyMaterial,
      inner: {
        'message': '',
        'sender': sender,
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
        'fileType': 'keyTransfer',
        'sequence': 1,
        'senderPublicKeyPackage': senderPublicKeyPackageJson,
        'recipientPublicKeyPackageHash': crypto.sha256
            .convert(utf8.encode(recipientPublicKeyPackageJson))
            .toString(),
      },
    );
  }

  String buildPublicKeyPackage({
    required SessionUser user,
    required IdentityKeyRecord record,
  }) {
    final payload = <String, Object?>{
      'type': publicKeyPackageType,
      'version': 1,
      'packageId':
          'pub_${DateTime.now().microsecondsSinceEpoch}_${_randomHex(6)}',
      'userId': user.id,
      'displayName': user.displayName,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'identityPublicKey': record.identityPublicKey,
      'encryptionPublicKey': record.encryptionPublicKey,
      'publicFingerprint': record.fingerprint,
      'keyId': record.keyId,
    };
    payload['packageHash'] =
        crypto.sha256.convert(utf8.encode(_canonicalJson(payload))).toString();
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  MailboxPublicKeyPackage parsePublicKeyPackage(String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid mailbox package.');
    }
    if (decoded['type']?.toString() != publicKeyPackageType) {
      throw const FormatException('Invalid mailbox package.');
    }
    final version = int.tryParse(decoded['version']?.toString() ?? '');
    if (version != 1 && version != 2 && version != 3) {
      throw const FormatException('Invalid mailbox package.');
    }
    final identityPublicKey = decoded['identityPublicKey']?.toString() ?? '';
    final encryptionPublicKey =
        decoded['encryptionPublicKey']?.toString() ?? '';
    final fingerprint = decoded['publicFingerprint']?.toString() ?? '';
    if (!identityPublicKey.startsWith('ed25519:') ||
        !encryptionPublicKey.startsWith('x25519:') ||
        fingerprint.isEmpty) {
      throw const FormatException('Invalid mailbox package.');
    }
    return MailboxPublicKeyPackage(
      packageId: decoded['packageId']?.toString() ?? '',
      userId: decoded['userId']?.toString() ?? '',
      displayName: decoded['displayName']?.toString() ?? '',
      keyId: decoded['keyId']?.toString() ?? '',
      identityPublicKey: identityPublicKey,
      encryptionPublicKey: encryptionPublicKey,
      publicFingerprint: fingerprint,
      rawJson: const JsonEncoder.withIndent('  ').convert(decoded),
    );
  }

  Future<MailboxPackageParseResult> parse(List<int> bytes) async {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid mailbox package.');
    }
    final packageId = decoded['packageId']?.toString();
    final version = int.tryParse(decoded['version']?.toString() ?? '');
    final publicKeyHash = decoded['publicKeyHash']?.toString();
    final signature = decoded['senderSignature']?.toString();
    if (version == currentPackageVersion &&
        packageId != null &&
        packageId.isNotEmpty) {
      return _parseV4(decoded, packageId);
    }
    if (packageId == null || packageId.isEmpty) {
      throw const FormatException('Invalid mailbox package.');
    }
    if (version != 1 && version != 2 && version != 3) {
      throw const FormatException('Invalid mailbox package.');
    }
    if (publicKeyHash != _publicKeyHash()) {
      throw const FormatException('Invalid mailbox package.');
    }
    if (signature == null || signature != _signature(decoded)) {
      throw const FormatException('Invalid mailbox package.');
    }
    final nonce = _b64Decode(decoded['nonce']?.toString() ?? '');
    final ciphertext =
        _b64Decode(decoded['payloadCiphertext']?.toString() ?? '');
    final mac = _b64Decode(decoded['payloadMac']?.toString() ?? '');
    final clear = await _cipher.decrypt(
      SecretBox(ciphertext, nonce: nonce, mac: Mac(mac)),
      secretKey: SecretKey(_devKeyBytes()),
    );
    final inner = jsonDecode(utf8.decode(clear));
    if (inner is! Map<String, dynamic>) {
      throw const FormatException('Invalid mailbox package.');
    }
    final sender = inner['sender']?.toString() ?? '';
    final fileType = inner['fileType']?.toString() ?? '';
    final sequence = int.tryParse(inner['sequence']?.toString() ?? '') ?? 0;
    final generatedAt =
        DateTime.tryParse(inner['generatedAt']?.toString() ?? '');
    if (sender.isEmpty ||
        fileType.isEmpty ||
        sequence < 1 ||
        generatedAt == null) {
      throw const FormatException('Invalid mailbox package.');
    }
    return MailboxPackageParseResult(
      packageId: packageId,
      message: inner['message']?.toString() ?? '',
      sender: sender,
      generatedAt: generatedAt,
      fileType: fileType,
      sequence: sequence,
      senderPublicKeyPackageJson: inner['senderPublicKeyPackage']?.toString(),
    );
  }

  Future<MailboxPackageBuildResult> _buildV4Package({
    required String packageIdPrefix,
    required String sender,
    required String recipientPublicKeyPackageJson,
    required IdentityKeyMaterial senderKeyMaterial,
    required Map<String, Object?> inner,
  }) async {
    final recipient = parsePublicKeyPackage(recipientPublicKeyPackageJson);
    final senderKeyPair = _x25519KeyPairFromMaterial(senderKeyMaterial);
    final recipientPublicKey =
        _x25519PublicKeyFromText(recipient.encryptionPublicKey);
    final packageId =
        '${packageIdPrefix}_${DateTime.now().microsecondsSinceEpoch}_${_randomHex(6)}';
    final nonce = _randomBytes(12);
    final header = <String, Object?>{
      'packageId': packageId,
      'version': currentPackageVersion,
      'type': 'e2ee.mailbox.encrypted-package',
      'algorithm': 'X25519+HKDF+ChaCha20Poly1305',
      'nonce': _b64(nonce),
      'sender': sender,
      'senderKeyId': senderKeyMaterial.record.keyId,
      'senderEncryptionPublicKey': senderKeyMaterial.record.encryptionPublicKey,
      'senderPublicFingerprint': senderKeyMaterial.record.fingerprint,
      'recipientKeyId': recipient.keyId,
      'recipientUserId': recipient.userId,
      'recipientEncryptionPublicKey': recipient.encryptionPublicKey,
      'recipientPublicFingerprint': recipient.publicFingerprint,
      'recipientPublicKeyPackageHash':
          crypto.sha256.convert(utf8.encode(recipient.rawJson)).toString(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    final headerJson = jsonEncode(header);
    try {
      final key = await _deriveV4PackageKey(
        keyPair: senderKeyPair,
        remotePublicKey: recipientPublicKey,
        packageId: packageId,
        senderPublicKey: senderKeyMaterial.record.encryptionPublicKey,
        recipientPublicKey: recipient.encryptionPublicKey,
      );
      try {
        final secretBox = await _cipher.encrypt(
          utf8.encode(jsonEncode(inner)),
          secretKey: key,
          nonce: nonce,
          aad: utf8.encode(headerJson),
        );
        final outer = <String, Object?>{
          ...header,
          'payloadCiphertext': _b64(secretBox.cipherText),
          'payloadMac': _b64(secretBox.mac.bytes),
        };
        outer['senderSignature'] = _signatureV4(outer);
        return MailboxPackageBuildResult(
          packageId: packageId,
          bytes: utf8.encode(jsonEncode(outer)),
        );
      } finally {
        key.destroy();
      }
    } finally {
      senderKeyPair.destroy();
    }
  }

  Future<MailboxPackageParseResult> _parseV4(
    Map<String, dynamic> decoded,
    String packageId,
  ) async {
    final signature = decoded['senderSignature']?.toString();
    if (signature == null || signature != _signatureV4(decoded)) {
      throw const FormatException('Invalid mailbox package.');
    }
    final material = await _readRecipientMaterial(decoded);
    if (material == null) {
      throw const FormatException('Invalid mailbox package.');
    }
    final senderPublicKeyText =
        decoded['senderEncryptionPublicKey']?.toString();
    if (senderPublicKeyText == null || senderPublicKeyText.isEmpty) {
      throw const FormatException('Invalid mailbox package.');
    }
    final localKeyPair = _x25519KeyPairFromMaterial(material);
    try {
      final key = await _deriveV4PackageKey(
        keyPair: localKeyPair,
        remotePublicKey: _x25519PublicKeyFromText(senderPublicKeyText),
        packageId: packageId,
        senderPublicKey: senderPublicKeyText,
        recipientPublicKey: material.record.encryptionPublicKey,
      );
      try {
        final header = Map<String, Object?>.from(decoded)
          ..remove('payloadCiphertext')
          ..remove('payloadMac')
          ..remove('senderSignature');
        final clear = await _cipher.decrypt(
          SecretBox(
            _b64Decode(decoded['payloadCiphertext']?.toString() ?? ''),
            nonce: _b64Decode(decoded['nonce']?.toString() ?? ''),
            mac: Mac(_b64Decode(decoded['payloadMac']?.toString() ?? '')),
          ),
          secretKey: key,
          aad: utf8.encode(jsonEncode(header)),
        );
        final inner = jsonDecode(utf8.decode(clear));
        if (inner is! Map<String, dynamic>) {
          throw const FormatException('Invalid mailbox package.');
        }
        return _parseInner(packageId, inner);
      } finally {
        key.destroy();
      }
    } finally {
      localKeyPair.destroy();
    }
  }

  Future<IdentityKeyMaterial?> _readRecipientMaterial(
    Map<String, dynamic> decoded,
  ) async {
    final keyId = decoded['recipientKeyId']?.toString();
    if (keyId != null && keyId.isNotEmpty) {
      final material = await _identityKeyManager.readMaterialByKeyId(keyId);
      if (material != null) return material;
    }
    final active = await _identityKeyManager.readMaterial();
    if (active == null) return null;
    final recipientPublicKey =
        decoded['recipientEncryptionPublicKey']?.toString();
    if (recipientPublicKey != null &&
        recipientPublicKey.isNotEmpty &&
        recipientPublicKey != active.record.encryptionPublicKey) {
      return null;
    }
    return active;
  }

  MailboxPackageParseResult _parseInner(
    String packageId,
    Map<String, dynamic> inner,
  ) {
    final sender = inner['sender']?.toString() ?? '';
    final fileType = inner['fileType']?.toString() ?? '';
    final sequence = int.tryParse(inner['sequence']?.toString() ?? '') ?? 0;
    final generatedAt =
        DateTime.tryParse(inner['generatedAt']?.toString() ?? '');
    if (sender.isEmpty ||
        fileType.isEmpty ||
        sequence < 1 ||
        generatedAt == null) {
      throw const FormatException('Invalid mailbox package.');
    }
    return MailboxPackageParseResult(
      packageId: packageId,
      message: inner['message']?.toString() ?? '',
      sender: sender,
      generatedAt: generatedAt,
      fileType: fileType,
      sequence: sequence,
      senderPublicKeyPackageJson: inner['senderPublicKeyPackage']?.toString(),
    );
  }

  Future<bool> processIntoLocalChat({
    required String userId,
    required SessionUser user,
    required MailboxPackageParseResult package,
  }) async {
    final processedKey = '$_processedPrefix$userId.${package.packageId}';
    if (await _storage.read(key: processedKey) == '1') return false;
    if (package.fileType == 'keyTransfer') {
      await _storage.write(key: processedKey, value: '1');
      return false;
    }
    final conversationId =
        'mailpkg_${crypto.sha1.convert(utf8.encode(package.sender)).toString().substring(0, 16)}';
    final conversations = [...await _cache.readConversations(userId)];
    final existingIndex =
        conversations.indexWhere((item) => item.id == conversationId);
    final summary = ConversationSummary(
      id: conversationId,
      title: package.sender,
      createdByUserId: userId,
      kind: 'mailbox',
      updatedAt: package.generatedAt,
    );
    if (existingIndex >= 0) {
      conversations[existingIndex] = summary;
    } else {
      conversations.add(summary);
    }
    await _cache.writeConversations(userId, conversations);
    final messages = [...await _cache.readMessages(userId, conversationId)];
    final messageId = 'mailpkg_msg_${package.packageId}';
    if (!messages.any((item) => item.id == messageId)) {
      messages.add(
        CiphertextMessage(
          id: messageId,
          conversationId: conversationId,
          senderUserId: package.sender,
          senderDeviceId: 'mailbox-package',
          ciphertext:
              'email-import-local-dev-v1:${base64Url.encode(utf8.encode(package.message)).replaceAll('=', '')}',
          nonce: '',
          headerJson: jsonEncode({
            'cryptoMode': 'localDevOnly',
            'source': 'mailboxPackage',
            'packageId': package.packageId,
            'fileType': package.fileType,
            'sequence': package.sequence,
          }),
          createdAt: package.generatedAt,
        ),
      );
      await _cache.writeMessages(userId, conversationId, messages);
      await _cache.writePlaintext(
          userId, conversationId, messageId, package.message);
    }
    await _storage.write(key: processedKey, value: '1');
    return true;
  }

  List<int> _devKeyBytes() =>
      crypto.sha256.convert(utf8.encode(_devKeyText)).bytes;

  String _publicKeyHash() => crypto.sha256.convert(_devKeyBytes()).toString();

  String _signature(Map<String, dynamic> outer) {
    final copy = Map<String, Object?>.from(outer)..remove('senderSignature');
    final canonical = _canonicalJson(copy);
    return crypto.Hmac(crypto.sha256, _devKeyBytes())
        .convert(utf8.encode(canonical))
        .toString();
  }

  String _signatureV4(Map<String, dynamic> outer) {
    final copy = Map<String, Object?>.from(outer)..remove('senderSignature');
    final canonical = _canonicalJson(copy);
    final sender = outer['senderEncryptionPublicKey']?.toString() ?? '';
    final recipient = outer['recipientEncryptionPublicKey']?.toString() ?? '';
    final key = crypto.sha256.convert(utf8.encode('$sender|$recipient')).bytes;
    return crypto.Hmac(crypto.sha256, key)
        .convert(utf8.encode(canonical))
        .toString();
  }

  Future<SecretKey> _deriveV4PackageKey({
    required SimpleKeyPair keyPair,
    required SimplePublicKey remotePublicKey,
    required String packageId,
    required String senderPublicKey,
    required String recipientPublicKey,
  }) async {
    final sharedSecret = await _keyExchange.sharedSecretKey(
      keyPair: keyPair,
      remotePublicKey: remotePublicKey,
    );
    try {
      return _hkdf.deriveKey(
        secretKey: sharedSecret,
        nonce: utf8.encode(_mailPackageKeySalt),
        info: utf8.encode('$packageId|$senderPublicKey|$recipientPublicKey'),
      );
    } finally {
      sharedSecret.destroy();
    }
  }

  SimpleKeyPairData _x25519KeyPairFromMaterial(IdentityKeyMaterial material) {
    return SimpleKeyPairData(
      _b64Decode(material.x25519PrivateKey),
      publicKey: _x25519PublicKeyFromText(material.record.encryptionPublicKey),
      type: KeyPairType.x25519,
    );
  }

  SimplePublicKey _x25519PublicKeyFromText(String value) {
    final encoded =
        value.startsWith('x25519:') ? value.substring('x25519:'.length) : value;
    return SimplePublicKey(
      _b64Decode(encoded),
      type: KeyPairType.x25519,
    );
  }

  String _canonicalJson(Map<String, Object?> data) {
    return jsonEncode(Map.fromEntries(
        data.entries.toList()..sort((a, b) => a.key.compareTo(b.key))));
  }

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256));

  String _randomHex(int length) => _randomBytes(length)
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();

  String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

  List<int> _b64Decode(String value) =>
      base64Url.decode(base64Url.normalize(value));
}

class MailboxPackageBuildResult {
  const MailboxPackageBuildResult({
    required this.packageId,
    required this.bytes,
  });

  final String packageId;
  final List<int> bytes;
}

class MailboxPackageParseResult {
  const MailboxPackageParseResult({
    required this.packageId,
    required this.message,
    required this.sender,
    required this.generatedAt,
    required this.fileType,
    required this.sequence,
    this.senderPublicKeyPackageJson,
  });

  final String packageId;
  final String message;
  final String sender;
  final DateTime generatedAt;
  final String fileType;
  final int sequence;
  final String? senderPublicKeyPackageJson;
}

class MailboxPublicKeyPackage {
  const MailboxPublicKeyPackage({
    required this.packageId,
    required this.userId,
    required this.displayName,
    required this.keyId,
    required this.identityPublicKey,
    required this.encryptionPublicKey,
    required this.publicFingerprint,
    required this.rawJson,
  });

  final String packageId;
  final String userId;
  final String displayName;
  final String keyId;
  final String identityPublicKey;
  final String encryptionPublicKey;
  final String publicFingerprint;
  final String rawJson;
}
