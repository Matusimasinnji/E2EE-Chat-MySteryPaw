import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../keys/data/device_key_repository.dart';
import '../data/mail_import_apply_service.dart';
import '../data/mail_inner_payload_models.dart';
import '../data/mail_package_codec.dart';
import '../data/mail_package_import_store.dart';
import '../data/mail_package_models.dart';
import '../data/mail_package_security_service.dart';
import '../data/mail_payload_crypto_service.dart';

class MailPackageImportPage extends ConsumerStatefulWidget {
  const MailPackageImportPage({super.key});

  @override
  ConsumerState<MailPackageImportPage> createState() =>
      _MailPackageImportPageState();
}

class _MailPackageImportPageState extends ConsumerState<MailPackageImportPage> {
  final _controller = TextEditingController();
  _ImportPreview? _preview;
  MailImportApplyResult? _applyResult;
  String? _error;
  bool _busy = false;
  bool _applying = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _parse() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    setState(() {
      _preview = null;
      _applyResult = null;
      _error = null;
      _busy = true;
    });

    final codec = MailPackageCodec();
    final store = MailPackageImportStore();
    var status = MailPackageImportStatus.invalidEnvelope;

    try {
      final envelope = codec.parseMailBody(_controller.text);
      final importedIds = await store.importedPackageIds(userId);
      try {
        codec.validateEnvelope(envelope, importedPackageIds: importedIds);
      } on FormatException catch (error) {
        final message = error.message;
        if (message.contains('already been imported')) {
          status = MailPackageImportStatus.duplicatePackage;
        } else if (message.contains('modified') ||
            message.contains('damaged')) {
          status = MailPackageImportStatus.invalidEnvelope;
        }
        rethrow;
      }

      final material =
          await ref.read(identityKeyManagerProvider).readMaterial();
      if (material == null) {
        status = MailPackageImportStatus.invalidSignature;
        throw const FormatException('Local identity key is not ready.');
      }

      final signatureOk = await MailPackageSecurityService(codec: codec)
          .verifyEnvelopeSignature(
        envelope: envelope,
        senderIdentityPublicKey: material.record.identityPublicKey,
      );
      if (!signatureOk) {
        status = MailPackageImportStatus.invalidSignature;
        throw const FormatException('Mail package signature is invalid.');
      }

      String innerJson;
      try {
        innerJson = await MailPayloadCryptoService().decryptLocalDev(
          userId: userId,
          payloadCiphertext: envelope.payloadCiphertext,
          payloadNonce: envelope.payloadNonce,
        );
      } catch (_) {
        status = MailPackageImportStatus.decryptFailed;
        throw const FormatException('Unable to decrypt inner payload.');
      }

      late final MailTypedInnerPayload typed;
      try {
        final decoded = jsonDecode(innerJson);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Inner payload is not an object.');
        }
        typed = MailInnerPayload.fromJson(decoded).toTyped();
      } on FormatException {
        status = MailPackageImportStatus.unsupportedPayloadType;
        rethrow;
      }

      final record = _recordForPayload(
        envelopePackageId: envelope.packageId,
        canonicalHash: envelope.integrity.canonicalHash,
        routingHint: envelope.routingHint,
        keyHint: envelope.keyHint,
        envelopeHash: envelope.integrity.canonicalHash,
        payload: typed,
      );
      status = MailPackageImportStatus.decryptedPreview;
      await store.writeRecord(userId, record);

      final applyState = await _resolveApplyState(
        userId: userId,
        payload: typed,
      );

      if (!mounted) return;
      setState(() {
        _preview = _ImportPreview(
          packageId: envelope.packageId,
          canonicalHash: envelope.integrity.canonicalHash,
          status: status,
          summary: _summaryForPayload(typed),
          localDevWarning: envelope.cipherSuite ==
              MailPayloadCryptoService.localDevCipherSuite,
          payload: typed,
          canApply: applyState.canApply,
          applyBlockedReason: applyState.blockedReason,
        );
      });
    } on FormatException catch (error) {
      await _writeFailedRecordIfPossible(
        codec: codec,
        store: store,
        userId: userId,
        status: status,
        note: error.message,
      );
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      await _writeFailedRecordIfPossible(
        codec: codec,
        store: store,
        userId: userId,
        status: status,
        note: 'Mail package import failed.',
      );
      if (mounted) setState(() => _error = 'Mail package import failed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<_ApplyState> _resolveApplyState({
    required String userId,
    required MailTypedInnerPayload payload,
  }) async {
    if (payload is! MailMessageInnerPayload) {
      return const _ApplyState(
        canApply: false,
        blockedReason: '该类型本阶段仅支持预览，暂不写入聊天。',
      );
    }
    final conversations =
        await ref.read(conversationCacheRepositoryProvider).readConversations(
              userId,
            );
    final exists = conversations.any(
      (item) => item.id == payload.conversationId,
    );
    if (!exists) {
      return const _ApplyState(
        canApply: false,
        blockedReason: '无法匹配本地会话，暂不自动创建真实联系人会话。',
      );
    }
    return const _ApplyState(canApply: true);
  }

  Future<void> _applyMessage() async {
    final preview = _preview;
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (preview == null || userId == null) return;
    final payload = preview.payload;
    if (payload is! MailMessageInnerPayload) return;

    setState(() {
      _applying = true;
      _error = null;
      _applyResult = null;
    });
    try {
      final result = await MailImportApplyService(
        cache: ref.read(conversationCacheRepositoryProvider),
        importStore: MailPackageImportStore(),
      ).applyMessagePayloadToConversation(
        userId: userId,
        packageId: preview.packageId,
        canonicalHash: preview.canonicalHash,
        payload: payload,
        localDevOnly: preview.localDevWarning,
      );
      if (!mounted) return;
      setState(() {
        _applyResult = result;
        _preview = _preview?.copyWith(status: result.status);
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = '写入聊天失败。');
      }
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  MailPackageImportRecord _recordForPayload({
    required String envelopePackageId,
    required String canonicalHash,
    required String routingHint,
    required String keyHint,
    required String envelopeHash,
    required MailTypedInnerPayload payload,
  }) {
    if (payload is MailMessageInnerPayload) {
      return MailPackageImportRecord(
        packageId: envelopePackageId,
        canonicalHash: canonicalHash,
        routingHint: routingHint,
        keyHint: keyHint,
        importedAt: DateTime.now().millisecondsSinceEpoch,
        status: MailPackageImportStatus.decryptedPreview,
        innerPackageId: payload.antiReplay['innerPackageId']?.toString(),
        innerMessageId: payload.messageId,
        conversationId: payload.conversationId,
        senderDeviceId: payload.senderDeviceId,
        messageSeq: payload.messageSeq,
        previousEnvelopeHash: payload.previousEnvelopeHash,
        envelopeHash: envelopeHash,
        note: 'Decrypted preview only. Not written to chat.',
      );
    }
    return MailPackageImportRecord(
      packageId: envelopePackageId,
      canonicalHash: canonicalHash,
      routingHint: routingHint,
      keyHint: keyHint,
      importedAt: DateTime.now().millisecondsSinceEpoch,
      status: MailPackageImportStatus.verifiedOuterAndInner,
      conversationId: _conversationIdForPayload(payload),
      envelopeHash: envelopeHash,
      note: 'Outer signature and inner payload verified. Not written to chat.',
    );
  }

  String _summaryForPayload(MailTypedInnerPayload payload) {
    if (payload is MailMessageInnerPayload) {
      final preview = payload.plaintextBody.length > 80
          ? '${payload.plaintextBody.substring(0, 80)}...'
          : payload.plaintextBody;
      return [
        'Type: message',
        'Message ID: ${payload.messageId}',
        'Conversation: ${payload.conversationId}',
        'Created at: ${payload.createdAt}',
        'Preview: $preview',
      ].join('\n');
    }
    if (payload is MailReceiptInnerPayload) {
      return [
        'Type: receipt',
        'Conversation: ${payload.conversationId}',
        'Received seq: ${payload.receivedSeq}',
        'Received at: ${payload.receivedAt}',
      ].join('\n');
    }
    if (payload is MailKeyPackageInnerPayload) {
      return [
        'Type: keyPackage',
        'Conversation: ${payload.conversationId}',
        'Key package: ${payload.keyPackageId}',
        'Created at: ${payload.createdAt}',
      ].join('\n');
    }
    if (payload is MailKeyCrossCheckInnerPayload) {
      return [
        'Type: keyCrossCheck',
        'Conversation: ${payload.conversationId}',
        'Key package: ${payload.keyPackageId}',
        'Created at: ${payload.createdAt}',
      ].join('\n');
    }
    if (payload is MailResendRequestInnerPayload) {
      return [
        'Type: resendRequest',
        'Conversation: ${payload.conversationId}',
        'Missing seq: ${payload.missingSeq.join(', ')}',
        'Created at: ${payload.createdAt}',
      ].join('\n');
    }
    if (payload is MailRevokeInnerPayload) {
      return [
        'Type: revoke',
        'Conversation: ${payload.conversationId}',
        'Target seq: ${payload.targetSeq}',
        'Reason: ${payload.reasonCode}',
        'Created at: ${payload.createdAt}',
      ].join('\n');
    }
    return 'Unsupported payload.';
  }

  String? _conversationIdForPayload(MailTypedInnerPayload payload) {
    return switch (payload) {
      MailMessageInnerPayload(:final conversationId) => conversationId,
      MailReceiptInnerPayload(:final conversationId) => conversationId,
      MailKeyCrossCheckInnerPayload(:final conversationId) => conversationId,
      MailKeyPackageInnerPayload(:final conversationId) => conversationId,
      MailResendRequestInnerPayload(:final conversationId) => conversationId,
      MailRevokeInnerPayload(:final conversationId) => conversationId,
      _ => null,
    };
  }

  Future<void> _writeFailedRecordIfPossible({
    required MailPackageCodec codec,
    required MailPackageImportStore store,
    required String userId,
    required MailPackageImportStatus status,
    required String note,
  }) async {
    try {
      final envelope = codec.parseMailBody(_controller.text);
      await store.writeRecord(
        userId,
        MailPackageImportRecord(
          packageId: envelope.packageId,
          canonicalHash: envelope.integrity.canonicalHash,
          routingHint: envelope.routingHint,
          keyHint: envelope.keyHint,
          importedAt: DateTime.now().millisecondsSinceEpoch,
          status: status,
          note: note,
        ),
      );
    } catch (_) {
      // Invalid raw text cannot be associated with a stable package id.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('导入邮箱加密包')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('解密预览'),
              subtitle: Text(
                '当前只校验外层、验证签名并解密 inner payload。message 类型可手动写入本地聊天。',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            minLines: 10,
            maxLines: 18,
            decoration: const InputDecoration(
              labelText: '粘贴邮件正文或 BEGIN/END 包体',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _parse,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.verified_outlined),
            label: const Text('校验并解密预览'),
          ),
          if (_preview != null) ...[
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _applyResult?.applied == true ? '已写入聊天' : '已解密预览',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    SelectableText(_preview!.summary),
                    const SizedBox(height: 8),
                    Text('packageId: ${_preview!.packageId}'),
                    Text('status: ${_preview!.status.name}'),
                    if (_preview!.localDevWarning) ...[
                      const SizedBox(height: 8),
                      Text(
                        MailPayloadCryptoService.localDevWarning,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _ApplyActions(
                      preview: _preview!,
                      result: _applyResult,
                      applying: _applying,
                      onApply: _applyMessage,
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('导入失败'),
                subtitle: Text(_error!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ApplyActions extends StatelessWidget {
  const _ApplyActions({
    required this.preview,
    required this.result,
    required this.applying,
    required this.onApply,
  });

  final _ImportPreview preview;
  final MailImportApplyResult? result;
  final bool applying;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    if (result != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(result.message ?? result.status.name),
          if (result.applied && result.conversationId != null) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () {
                final conversationId = result.conversationId!;
                final messageId = result.messageId;
                context.go(
                  messageId == null
                      ? '/chats/$conversationId'
                      : '/chats/$conversationId?messageId=$messageId',
                );
              },
              icon: const Icon(Icons.open_in_new),
              label: const Text('打开聊天'),
            ),
          ],
        ],
      );
    }
    if (preview.canApply) {
      return FilledButton.tonalIcon(
        onPressed: applying ? null : onApply,
        icon: applying
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chat_bubble_outline),
        label: const Text('写入聊天'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilledButton.tonalIcon(
          onPressed: null,
          icon: const Icon(Icons.chat_bubble_outline),
          label: const Text('写入聊天'),
        ),
        if (preview.applyBlockedReason != null) ...[
          const SizedBox(height: 8),
          Text(preview.applyBlockedReason!),
        ],
      ],
    );
  }
}

class _ImportPreview {
  const _ImportPreview({
    required this.packageId,
    required this.canonicalHash,
    required this.status,
    required this.summary,
    required this.localDevWarning,
    required this.payload,
    required this.canApply,
    this.applyBlockedReason,
  });

  final String packageId;
  final String canonicalHash;
  final MailPackageImportStatus status;
  final String summary;
  final bool localDevWarning;
  final MailTypedInnerPayload payload;
  final bool canApply;
  final String? applyBlockedReason;

  _ImportPreview copyWith({MailPackageImportStatus? status}) {
    return _ImportPreview(
      packageId: packageId,
      canonicalHash: canonicalHash,
      status: status ?? this.status,
      summary: summary,
      localDevWarning: localDevWarning,
      payload: payload,
      canApply: canApply,
      applyBlockedReason: applyBlockedReason,
    );
  }
}

class _ApplyState {
  const _ApplyState({
    required this.canApply,
    this.blockedReason,
  });

  final bool canApply;
  final String? blockedReason;
}
