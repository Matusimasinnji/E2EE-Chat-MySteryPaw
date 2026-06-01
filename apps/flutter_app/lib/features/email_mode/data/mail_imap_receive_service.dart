import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../security/identity_key_manager.dart';
import '../../../security/group_key_store.dart';
import '../../../security/message_crypto.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import 'email_account_models.dart';
import 'email_mode_repository.dart';
import 'mail_import_apply_service.dart';
import 'mail_conversation_key_store.dart';
import 'mail_inner_payload_models.dart';
import 'mail_mime_parser.dart';
import 'mail_package_codec.dart';
import 'mail_package_import_store.dart';
import 'mail_package_models.dart';
import 'mail_package_security_service.dart';
import 'mail_payload_crypto_service.dart';

class MailImapException implements Exception {
  const MailImapException(this.message,
      {this.kind = MailImapErrorKind.unknown});

  final String message;
  final MailImapErrorKind kind;

  @override
  String toString() => message;
}

enum MailImapErrorKind {
  authenticationFailed,
  serverUnreachable,
  tlsFailed,
  providerRejected,
  unknown,
}

extension MailImapErrorKindX on MailImapErrorKind {
  String get userMessage {
    return switch (this) {
      MailImapErrorKind.authenticationFailed => '认证失败，请检查邮箱账号和授权码。',
      MailImapErrorKind.serverUnreachable => '服务器不可达，请检查主机、端口和网络。',
      MailImapErrorKind.tlsFailed => 'TLS 连接失败，请检查 SSL 设置。',
      MailImapErrorKind.providerRejected => '邮箱服务商拒绝 IMAP 访问。',
      MailImapErrorKind.unknown => 'IMAP 操作失败。',
    };
  }
}

class MailImapConnectRequest {
  const MailImapConnectRequest({
    required this.host,
    required this.port,
    required this.secure,
    required this.username,
    required this.password,
    this.limit = 20,
  });

  final String host;
  final int port;
  final bool secure;
  final String username;
  final String password;
  final int limit;
}

class MailImapRawMessage {
  const MailImapRawMessage({
    required this.id,
    required this.subject,
    required this.body,
  });

  final String id;
  final String subject;
  final String body;
}

abstract class MailImapTransport {
  Future<void> checkLogin(MailImapConnectRequest request);

  Future<List<MailImapRawMessage>> fetchRecentMessages(
    MailImapConnectRequest request,
  );
}

class MailImapPackageResult {
  const MailImapPackageResult({
    required this.packageId,
    required this.status,
    this.canonicalHash,
    this.payload,
    this.canApply = false,
    this.mailBody,
    this.error,
  });

  final String packageId;
  final MailPackageImportStatus status;
  final String? canonicalHash;
  final MailTypedInnerPayload? payload;
  final bool canApply;
  final String? mailBody;
  final String? error;
}

class MailImapScanResult {
  const MailImapScanResult({
    required this.account,
    required this.scannedMessages,
    required this.foundPackages,
    required this.duplicatePackages,
    required this.decryptedPackages,
    required this.decryptFailed,
    required this.applicableMessages,
    required this.results,
  });

  final EmailAccount account;
  final int scannedMessages;
  final int foundPackages;
  final int duplicatePackages;
  final int decryptedPackages;
  final int decryptFailed;
  final int applicableMessages;
  final List<MailImapPackageResult> results;

  int get attachmentPackages => results
      .where((result) =>
          result.payload is MailAttachmentManifestInnerPayload ||
          result.payload is MailAttachmentChunkInnerPayload)
      .length;

  int get receiptPackages => results
      .where((result) => result.payload is MailReceiptInnerPayload)
      .length;

  int get revokePackages => results
      .where((result) => result.payload is MailRevokeInnerPayload)
      .length;

  int get resendRequestPackages => results
      .where((result) => result.payload is MailResendRequestInnerPayload)
      .length;
}

class MailImapReceiveService {
  MailImapReceiveService({
    required EmailModeRepository emailRepository,
    required MailPackageImportStore importStore,
    required ConversationCacheRepository conversationCache,
    IdentityKeyManager? identityKeyManager,
    MailConversationKeyStore? conversationKeyStore,
    MailImapTransport? transport,
  })  : _emailRepository = emailRepository,
        _importStore = importStore,
        _conversationCache = conversationCache,
        _identityKeyManager = identityKeyManager ?? IdentityKeyManager(),
        _conversationKeyStore =
            conversationKeyStore ?? MailConversationKeyStore(),
        _transport = transport ?? SocketMailImapTransport();

  final EmailModeRepository _emailRepository;
  final MailPackageImportStore _importStore;
  final ConversationCacheRepository _conversationCache;
  final IdentityKeyManager _identityKeyManager;
  final MailConversationKeyStore _conversationKeyStore;
  final MailImapTransport _transport;

  Future<void> testLogin({required EmailAccount account}) async {
    final credential = await _emailRepository.readCredential(
      account.credentialRef,
    );
    final request = _buildRequest(account, credential, limit: 1);
    try {
      await _transport.checkLogin(request);
      await _emailRepository.updateAccountHealth(
        account,
        lastImapCheckAt: DateTime.now().millisecondsSinceEpoch,
        lastImapError: '',
        lastError: '',
      );
    } catch (error) {
      final message = _safeError(error);
      await _emailRepository.updateAccountHealth(
        account,
        lastImapError: message,
        lastError: message,
      );
      throw MailImapException(message, kind: _classify(message));
    }
  }

  Future<MailImapScanResult> scanAccount({
    required String userId,
    required EmailAccount account,
    int limit = 20,
  }) async {
    final credential = await _emailRepository.readCredential(
      account.credentialRef,
    );
    final request = _buildRequest(account, credential, limit: limit);
    final messages = await _transport.fetchRecentMessages(request);
    final codec = MailPackageCodec();
    final security = MailPackageSecurityService(codec: codec);
    final material = await _identityKeyManager.readMaterial();
    final imported = await _importStore.importedPackageIds(userId);
    final scanned = await _importStore.scannedMessageIds(userId, account.id);
    final conversations = await _conversationCache.readConversations(userId);
    final conversationIds = conversations.map((item) => item.id).toSet();
    var found = 0;
    var duplicate = 0;
    var decrypted = 0;
    var decryptFailed = 0;
    var applicable = 0;
    final results = <MailImapPackageResult>[];
    final scannedThisRun = <String>[];
    const mimeParser = MailMimeParser();

    for (final message in messages) {
      if (scanned.contains(message.id)) {
        continue;
      }
      scannedThisRun.add(message.id);
      final parsedMime =
          mimeParser.parse('${message.subject}\n${message.body}');
      final packages = parsedMime.packageTexts;
      if (packages.isEmpty) {
        continue;
      }
      for (final packageText in packages) {
        found += 1;
        MailPackageEnvelope envelope;
        try {
          envelope = codec.parseMailBody(packageText);
        } catch (error) {
          decryptFailed += 1;
          results.add(MailImapPackageResult(
            packageId: message.id,
            status: MailPackageImportStatus.invalidEnvelope,
            error: _safeError(error),
          ));
          continue;
        }
        if (imported.contains(envelope.packageId)) {
          duplicate += 1;
          results.add(MailImapPackageResult(
            packageId: envelope.packageId,
            status: MailPackageImportStatus.duplicatePackage,
          ));
          continue;
        }
        try {
          codec.validateEnvelope(envelope);
          if (material == null) {
            throw const MailImapException('Local identity key is not ready.');
          }
          final payloadCrypto = MailPayloadCryptoService();
          String innerJson;
          if (envelope.cipherSuite ==
              MailPayloadCryptoService.deviceCipherSuite) {
            final header = payloadCrypto.tryReadDevicePayloadHeader(
              envelope.payloadCiphertext,
            );
            final senderIdentityPublicKey =
                header?['senderIdentityPublicKey']?.toString();
            if (senderIdentityPublicKey == null ||
                senderIdentityPublicKey.isEmpty) {
              throw const MailImapException('Missing sender public key.');
            }
            final signatureOk = await security.verifyEnvelopeSignature(
              envelope: envelope,
              senderIdentityPublicKey: senderIdentityPublicKey,
            );
            if (!signatureOk) {
              throw const MailImapException('Invalid mail package signature.');
            }
            innerJson = await payloadCrypto.decryptForDevice(
              material: material,
              payloadCiphertext: envelope.payloadCiphertext,
              payloadNonce: envelope.payloadNonce,
            );
          } else if (envelope.cipherSuite ==
              MailPayloadCryptoService.conversationKeyCipherSuite) {
            final keyRecord = await _conversationKeyStore.readByHint(
              userId,
              envelope.keyHint,
            );
            if (keyRecord == null) {
              throw const MailImapException(
                'Missing imported mail conversation key.',
              );
            }
            innerJson = await payloadCrypto.decryptWithConversationKey(
              keyBytes: keyRecord.keyBytes,
              conversationId: keyRecord.conversationId,
              keyVersion: keyRecord.keyVersion,
              payloadCiphertext: envelope.payloadCiphertext,
              payloadNonce: envelope.payloadNonce,
            );
          } else {
            final signatureOk = await security.verifyEnvelopeSignature(
              envelope: envelope,
              senderIdentityPublicKey: material.record.identityPublicKey,
            );
            if (!signatureOk) {
              throw const MailImapException('Invalid mail package signature.');
            }
            innerJson = await payloadCrypto.decryptLocalDev(
              userId: userId,
              payloadCiphertext: envelope.payloadCiphertext,
              payloadNonce: envelope.payloadNonce,
            );
          }
          final decoded = jsonDecode(innerJson);
          if (decoded is! Map<String, dynamic>) {
            throw const FormatException('Inner payload is not an object.');
          }
          final payload = MailInnerPayload.fromJson(decoded).toTyped();
          if (payload is MailKeyPackageInnerPayload) {
            await _importKeyPackage(
              userId: userId,
              payload: payload,
            );
          }
          final canApply = payload is MailMessageInnerPayload &&
              conversationIds.contains(payload.conversationId);
          decrypted += 1;
          if (canApply) applicable += 1;
          results.add(MailImapPackageResult(
            packageId: envelope.packageId,
            status: MailPackageImportStatus.decryptedPreview,
            canonicalHash: envelope.integrity.canonicalHash,
            payload: payload,
            canApply: canApply,
            mailBody: packageText,
          ));
        } catch (error) {
          decryptFailed += 1;
          results.add(MailImapPackageResult(
            packageId: envelope.packageId,
            status: MailPackageImportStatus.decryptFailed,
            error: _safeError(error),
          ));
        }
      }
    }
    await _importStore.markScannedMessageIds(
      userId,
      account.id,
      scannedThisRun,
    );

    await _emailRepository.updateAccountHealth(
      account,
      lastReceiveSuccessAt: DateTime.now().millisecondsSinceEpoch,
      lastImapError: '',
      lastError: '',
    );
    return MailImapScanResult(
      account: account,
      scannedMessages: messages.length,
      foundPackages: found,
      duplicatePackages: duplicate,
      decryptedPackages: decrypted,
      decryptFailed: decryptFailed,
      applicableMessages: applicable,
      results: results,
    );
  }

  Future<MailImportApplyResult> applyScanResult({
    required String userId,
    required MailImapPackageResult result,
    required bool localDevOnly,
  }) async {
    final payload = result.payload;
    if (payload is! MailMessageInnerPayload) {
      return const MailImportApplyResult(
        status: MailPackageImportStatus.unsupportedPayloadType,
        message: 'This payload type can only be previewed.',
      );
    }
    return MailImportApplyService(
      cache: _conversationCache,
      importStore: _importStore,
    ).applyMessagePayloadToConversation(
      userId: userId,
      packageId: result.packageId,
      canonicalHash: result.canonicalHash ?? 'imap-scan-preview',
      payload: payload,
      localDevOnly: localDevOnly,
    );
  }

  Future<void> _importKeyPackage({
    required String userId,
    required MailKeyPackageInnerPayload payload,
  }) async {
    final groupStore = SecureGroupKeyStore(userId: userId);
    final senderUserId = _senderUserIdFromEncryptedKeyEnvelope(
      payload.encryptedKeyEnvelope,
    );
    await MessageCryptoService(
      identityKeyManager: _identityKeyManager,
      groupKeyStore: groupStore,
    ).importGroupKeyEnvelopes(
      envelopes: [
        GroupKeyEnvelope(
          id: payload.keyPackageId,
          conversationId: payload.conversationId,
          keyVersion: payload.conversationEpoch,
          recipientUserId: userId,
          recipientDeviceId: payload.recipientDeviceId,
          senderUserId: senderUserId,
          senderDeviceId: payload.senderDeviceId,
          encryptedGroupKey: payload.encryptedKeyEnvelope,
          algorithm: MessageCryptoService.groupEnvelopeAlgorithm,
          createdAt: DateTime.fromMillisecondsSinceEpoch(payload.createdAt),
        ),
      ],
    );
    final groupKey = await groupStore.read(
      conversationId: payload.conversationId,
      keyVersion: payload.conversationEpoch,
    );
    if (groupKey == null) return;
    final keyHint = MailPackageSecurityService().keyHint(
      conversationSecret: 'mail-group:${groupKey.keyBytes}',
      keyVersion: payload.conversationEpoch,
    );
    await _conversationKeyStore.write(
      MailConversationKeyRecord(
        userId: userId,
        conversationId: payload.conversationId,
        keyVersion: payload.conversationEpoch,
        keyHint: keyHint,
        keyBytes: groupKey.keyBytes,
        createdAt: payload.createdAt,
        source: 'importedKeyPackage',
        senderDeviceId: payload.senderDeviceId,
        recipientDeviceId: payload.recipientDeviceId,
      ),
    );
  }

  String _senderUserIdFromEncryptedKeyEnvelope(String encryptedKeyEnvelope) {
    try {
      final decoded = jsonDecode(encryptedKeyEnvelope);
      if (decoded is Map<String, dynamic>) {
        final header = decoded['header'];
        if (header is Map<String, dynamic>) {
          return header['senderUserId']?.toString() ?? 'unknown';
        }
      }
    } catch (_) {
      // Keep import best-effort; trust resolution is handled separately.
    }
    return 'unknown';
  }

  MailImapConnectRequest _buildRequest(
    EmailAccount account,
    String? credential, {
    required int limit,
  }) {
    if (!account.enabled) {
      throw const MailImapException('Mail account is disabled.');
    }
    if (!account.role.canReceive) {
      throw const MailImapException('Mail account cannot receive.');
    }
    if (account.imapHost.trim().isEmpty ||
        account.imapPort <= 0 ||
        account.imapPort > 65535) {
      throw const MailImapException('IMAP host or port is not configured.');
    }
    if (credential == null || credential.isEmpty) {
      throw const MailImapException('Mail account credential is missing.');
    }
    return MailImapConnectRequest(
      host: account.imapHost.trim(),
      port: account.imapPort,
      secure: account.imapSecure,
      username: account.emailAddress.trim(),
      password: credential,
      limit: limit,
    );
  }

  String _safeError(Object error) {
    final text = error.toString();
    if (text.length <= 240) return text;
    return '${text.substring(0, 240)}...';
  }

  MailImapErrorKind _classify(String error) {
    final text = error.toLowerCase();
    if (text.contains('auth') ||
        text.contains('login') ||
        text.contains('no ')) {
      return MailImapErrorKind.authenticationFailed;
    }
    if (text.contains('tls') || text.contains('ssl')) {
      return MailImapErrorKind.tlsFailed;
    }
    if (text.contains('socket') ||
        text.contains('timed out') ||
        text.contains('host')) {
      return MailImapErrorKind.serverUnreachable;
    }
    if (text.contains('denied') || text.contains('rejected')) {
      return MailImapErrorKind.providerRejected;
    }
    return MailImapErrorKind.unknown;
  }
}

class SocketMailImapTransport implements MailImapTransport {
  const SocketMailImapTransport({this.timeout = const Duration(seconds: 25)});

  final Duration timeout;

  @override
  Future<void> checkLogin(MailImapConnectRequest request) async {
    final client = await _ImapClient.connect(request, timeout: timeout);
    try {
      await client.login(request);
      await client.command('LOGOUT');
    } finally {
      await client.close();
    }
  }

  @override
  Future<List<MailImapRawMessage>> fetchRecentMessages(
    MailImapConnectRequest request,
  ) async {
    final client = await _ImapClient.connect(request, timeout: timeout);
    try {
      await client.login(request);
      await client.command('SELECT INBOX');
      final search = await client.command('SEARCH ALL');
      final ids = search
          .expand((line) => line.startsWith('* SEARCH')
              ? line.substring('* SEARCH'.length).trim().split(RegExp(r'\s+'))
              : const <String>[])
          .where((id) => id.trim().isNotEmpty)
          .toList();
      final recent = ids.length <= request.limit
          ? ids
          : ids.sublist(ids.length - request.limit);
      final messages = <MailImapRawMessage>[];
      for (final id in recent) {
        final lines = await client.command('FETCH $id BODY.PEEK[]');
        final raw = lines.join('\n');
        messages.add(MailImapRawMessage(
          id: id,
          subject: _extractSubject(raw),
          body: raw,
        ));
      }
      await client.command('LOGOUT');
      return messages;
    } finally {
      await client.close();
    }
  }

  String _extractSubject(String raw) {
    for (final line in raw.split('\n')) {
      if (line.toLowerCase().startsWith('subject:')) {
        return line.substring('subject:'.length).trim();
      }
    }
    return '';
  }
}

class _ImapClient {
  _ImapClient._(this._socket, this._lines, this._timeout);

  final Socket _socket;
  final StreamIterator<String> _lines;
  final Duration _timeout;
  int _tag = 0;

  static Future<_ImapClient> connect(
    MailImapConnectRequest request, {
    required Duration timeout,
  }) async {
    final socket = request.secure
        ? await SecureSocket.connect(
            request.host,
            request.port,
            timeout: timeout,
          )
        : await Socket.connect(request.host, request.port, timeout: timeout);
    final client = _ImapClient._(
      socket,
      StreamIterator(utf8.decoder.bind(socket).transform(const LineSplitter())),
      timeout,
    );
    final greeting = await client._nextLine();
    if (!greeting.contains('OK')) {
      throw MailImapException('IMAP greeting failed: $greeting');
    }
    return client;
  }

  Future<void> login(MailImapConnectRequest request) async {
    await command(
      'LOGIN ${_quote(request.username)} ${_quote(request.password)}',
    );
  }

  Future<List<String>> command(String command) async {
    final tag = 'A${(++_tag).toString().padLeft(4, '0')}';
    _socket.write('$tag $command\r\n');
    final lines = <String>[];
    while (true) {
      final line = await _nextLine();
      lines.add(line);
      if (line.startsWith('$tag ')) {
        if (!line.contains(' OK')) {
          throw MailImapException('IMAP command failed: $line');
        }
        return lines;
      }
    }
  }

  Future<String> _nextLine() async {
    final hasLine = await _lines.moveNext().timeout(_timeout);
    if (!hasLine) throw const MailImapException('IMAP connection closed.');
    return _lines.current;
  }

  Future<void> close() async {
    await _lines.cancel();
    await _socket.close();
  }

  String _quote(String value) {
    return '"${value.replaceAll('\\', r'\\').replaceAll('"', r'\"')}"';
  }
}
