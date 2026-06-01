import 'dart:convert';
import 'dart:async';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../contacts/data/contact_repository.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../../security/message_crypto.dart';
import '../../keys/data/device_key_repository.dart';
import '../../settings/presentation/widgets/settings_group.dart';
import '../data/contact_device_key_store.dart';
import '../data/email_account_models.dart';
import '../data/email_mode_repository.dart';
import '../data/email_outbox_queue_service.dart';
import '../data/email_outbox_repository.dart';
import '../data/mail_auto_scan_service.dart';
import '../data/mail_conversation_key_store.dart';
import '../data/mail_attachment_import_store.dart';
import '../data/mail_attachment_package_service.dart';
import '../data/mail_imap_receive_service.dart';
import '../data/mail_inner_payload_models.dart';
import '../data/mail_package_codec.dart';
import '../data/mail_package_import_store.dart';
import '../data/mail_package_security_service.dart';
import '../data/mail_payload_crypto_service.dart';
import '../data/mail_receipt_flow_service.dart';
import '../data/mail_resend_flow_service.dart';
import '../data/mail_revoke_flow_service.dart';
import '../data/mail_smtp_send_service.dart';

class EmailWorkbenchPage extends ConsumerStatefulWidget {
  const EmailWorkbenchPage({super.key});

  @override
  ConsumerState<EmailWorkbenchPage> createState() => _EmailWorkbenchPageState();
}

class _EmailWorkbenchPageState extends ConsumerState<EmailWorkbenchPage> {
  final _commandController = TextEditingController();
  _EmailTarget? _selectedTarget;
  Timer? _autoScanTimer;

  @override
  void initState() {
    super.initState();
    _autoScanTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _runAutoScanTick(),
    );
    unawaited(_runAutoScanTick());
  }

  @override
  void dispose() {
    _autoScanTimer?.cancel();
    _commandController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    if (userId == null) return const SizedBox.shrink();

    final emailModeEnabled = ref.watch(emailModeEnabledProvider(userId));
    return emailModeEnabled.when(
      data: (enabled) {
        if (!enabled) return const _EmailModeDisabledView();
        return _buildWorkbench(context);
      },
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        body: Center(child: Text('邮箱模式状态读取失败：$error')),
      ),
    );
  }

  Widget _buildWorkbench(BuildContext context) {
    final accounts = ref.watch(emailAccountsProvider);
    final recipients = ref.watch(emailRecipientsProvider);
    final contacts = ref.watch(contactsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(
        centerTitle: false,
        title: Text(
          _selectedTarget == null ? '邮箱' : _selectedTarget!.title,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
        ),
        leading: _selectedTarget == null
            ? null
            : IconButton(
                tooltip: '返回邮箱列表',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _selectedTarget = null),
              ),
        actions: [
          IconButton(
            tooltip: '扫描收件箱',
            icon: const Icon(Icons.mark_email_read_outlined),
            onPressed: _scanInbox,
          ),
          IconButton(
            tooltip: '导入加密包',
            icon: const Icon(Icons.input_outlined),
            onPressed: () => context.push('/email-mode/import'),
          ),
          IconButton(
            tooltip: '邮箱设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/email-mode'),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'sendQueue') _sendOutboxQueue();
              if (value == 'pauseQueue') _pauseOutboxQueue();
              if (value == 'resumeQueue') _resumeOutboxQueue();
              if (value == 'clearHistory') _clearOutboxHistory();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'sendQueue', child: Text('批量发送队列')),
              PopupMenuItem(value: 'pauseQueue', child: Text('暂停队列')),
              PopupMenuItem(value: 'resumeQueue', child: Text('恢复队列')),
              PopupMenuItem(value: 'clearHistory', child: Text('清理已取消任务')),
            ],
          ),
        ],
      ),
      body: _selectedTarget == null
          ? _EmailTargetList(
              accounts: accounts,
              recipients: recipients,
              contacts: contacts,
              onAddRecipient: _addRecipient,
              onSelectTarget: (target) {
                setState(() => _selectedTarget = target);
              },
            )
          : _EmailThreadView(
              target: _selectedTarget!,
              controller: _commandController,
              onSubmit: _sendToSelectedTarget,
              onCopyLatestTask: _copyLatestTask,
              onDeleteTask: _deleteTask,
              onCopyTask: _copyTask,
              onManualSent: _markManualSent,
              onCancelTask: _cancelTask,
              onRestoreReady: _restoreReady,
              onSendTask: _sendTaskBySmtp,
              onShowDetails: _showTaskDetails,
              onAttachFile: _attachFileToSelectedTarget,
            ),
    );
  }

  Future<void> _sendToSelectedTarget() async {
    final user = ref.read(sessionControllerProvider).user;
    final userId = user?.id;
    final target = _selectedTarget;
    if (userId == null || target == null) return;
    final text = _commandController.text.trim();
    if (text.isEmpty) return;

    final material = await ref.read(identityKeyManagerProvider).readMaterial();
    if (material == null) {
      _showSnack('请先生成本机身份密钥后再生成邮箱包。');
      return;
    }

    final accounts = await ref.read(emailAccountsProvider.future);
    final sendAccounts = accounts
        .where((account) => account.enabled && account.role.canSend)
        .toList(growable: false);
    if (sendAccounts.isEmpty) {
      _showSnack('没有可用发件账号，请先在邮箱设置中添加账号。');
      return;
    }

    final toEmail = await _resolveTargetEmail(target);
    if (toEmail == null || toEmail.trim().isEmpty) return;

    final fromAccount = sendAccounts.firstWhere(
      (account) => account.isDefaultSender,
      orElse: () => sendAccounts.first,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final messageId = _newId('mail_msg');
    final innerPackageId = _newId('inner_pkg');
    final conversationId = target.targetId;
    final senderDeviceId = material.record.serverDeviceId?.isNotEmpty == true
        ? material.record.serverDeviceId!
        : material.record.keyId;
    final innerPayload = MailMessageInnerPayload(
      conversationId: conversationId,
      conversationEpoch: 0,
      messageSeq: now,
      previousEnvelopeHash: '',
      senderUserId: userId,
      senderDeviceId: senderDeviceId,
      recipientUserIds: [target.targetId],
      keyVersion: 0,
      message: {
        'kind': 'text',
        'messageId': messageId,
        'body': text,
        'attachments': const <Object?>[],
      },
      receiptPolicy: const {
        'requestReceipt': false,
        'receiptMode': 'off',
      },
      antiReplay: {
        'innerPackageId': innerPackageId,
        'createdAt': now,
        'expiresAt': now + const Duration(days: 7).inMilliseconds,
      },
    );

    final codec = MailPackageCodec();
    final payloadJson = codec.canonicalJson(innerPayload.toJson());
    final crypto = MailPayloadCryptoService();
    final security = MailPackageSecurityService(codec: codec);
    final recipientDevice = await _recipientDeviceForTarget(userId, target);
    _PreparedMailConversationKey? conversationKey;
    late MailPayloadCipherResult encryptedPayload;
    late String cipherSuite;
    late String keyHint;
    if (target.kind == _EmailTargetKind.contact) {
      if (recipientDevice == null) {
        _showSnack('该联系人还没有可用的设备公钥，无法生成正式邮箱包。请先扫码或导入对方设备公钥。');
        return;
      }
      conversationKey = await _ensureConversationKeyForTarget(
        userId: userId,
        target: target,
        fromAccount: fromAccount,
        toEmail: toEmail,
        material: material,
        recipientDevice: recipientDevice,
      );
      if (conversationKey == null) return;
      encryptedPayload = await crypto.encryptWithConversationKey(
        cleartext: payloadJson,
        conversationId: conversationId,
        keyVersion: conversationKey.record.keyVersion,
        keyBytes: conversationKey.record.keyBytes,
      );
      cipherSuite = MailPayloadCryptoService.conversationKeyCipherSuite;
      keyHint = conversationKey.record.keyHint;
    } else {
      final ok = await _confirmLocalDevOnlySend();
      if (!ok) return;
      encryptedPayload = await crypto.encryptLocalDev(
        userId: userId,
        cleartext: payloadJson,
      );
      cipherSuite = MailPayloadCryptoService.localDevCipherSuite;
      keyHint = security.keyHint(
        conversationSecret: 'local-dev-only:$userId:$conversationId',
        keyVersion: 0,
      );
    }
    final packageId = security.newPackageId();
    final createdAtBucket = security.createdAtBucket(now);
    final envelope = await security.signEnvelope(
      material: material,
      packageId: packageId,
      routingHint: security.routingHint(
        routingSecret: 'local-dev-only:$userId',
        conversationId: conversationId,
        epochBucket: createdAtBucket,
      ),
      keyHint: keyHint,
      createdAtBucket: createdAtBucket,
      payloadCiphertext: encryptedPayload.payloadCiphertext,
      payloadNonce: encryptedPayload.payloadNonce,
      cipherSuite: cipherSuite,
    );
    final task = EmailOutboxTask(
      id: _newId('mail_task'),
      userId: userId,
      targetType: target.kind == _EmailTargetKind.contact
          ? EmailOutboxTargetType.contact
          : EmailOutboxTargetType.customRecipient,
      targetId: target.targetId,
      toEmail: toEmail,
      fromAccountId: fromAccount.id,
      packageId: packageId,
      mailBody: codec.buildMailBody(envelope),
      status: EmailOutboxTaskStatus.ready,
      error: conversationKey == null
          ? 'local-dev-only / 等待 SMTP 发送。${MailPayloadCryptoService.localDevWarning}'
          : '设备密钥保护 / 已生成会话密钥包和消息包，等待 SMTP 发送。',
      createdAt: now,
      updatedAt: now,
      isPlaceholderPackage: false,
      innerPayloadType: innerPayload.type.name,
      keyVersion: conversationKey?.record.keyVersion ?? 0,
      sendOrder: now,
      dependencyTaskIds: conversationKey?.dependencyTaskIds ?? const [],
      parentKeyPackageTaskId: conversationKey?.keyPackageTaskId,
      packageRole: EmailOutboxPackageRole.message,
      conversationId: conversationId,
      plaintextPreviewLocalOnly: _preview(text),
      cryptoModeOverride:
          conversationKey == null ? 'localDevOnly' : 'deviceKey',
    );
    await ref.read(emailOutboxRepositoryProvider).saveTask(task);
    ref.invalidate(emailOutboxTasksProvider);
    ref.invalidate(emailOutboxTasksForTargetProvider(target.targetId));
    _commandController.clear();
    setState(() {
      _selectedTarget = target.copyWith(emailAddress: toEmail);
    });
    _showSnack('已生成本地加密包：等待 SMTP 接入。');
  }

  Future<void> _attachFileToSelectedTarget() async {
    final user = ref.read(sessionControllerProvider).user;
    final userId = user?.id;
    final target = _selectedTarget;
    if (userId == null || target == null) return;
    final picked = await FilePicker.platform.pickFiles(withData: true);
    final file = picked?.files.single;
    final bytes = file?.bytes;
    if (file == null || bytes == null || bytes.isEmpty) return;

    final material = await ref.read(identityKeyManagerProvider).readMaterial();
    if (material == null) {
      _showSnack('请先生成本机身份密钥后再生成邮箱附件包。');
      return;
    }
    final accounts = await ref.read(emailAccountsProvider.future);
    final sendAccounts = accounts
        .where((account) => account.enabled && account.role.canSend)
        .toList(growable: false);
    if (sendAccounts.isEmpty) {
      _showSnack('没有可用发件账号，请先在邮箱设置中添加账号。');
      return;
    }
    final toEmail = await _resolveTargetEmail(target);
    if (toEmail == null || toEmail.trim().isEmpty) return;
    final fromAccount = sendAccounts.firstWhere(
      (account) => account.isDefaultSender,
      orElse: () => sendAccounts.first,
    );
    final recipientDevice = await _recipientDeviceForTarget(userId, target);
    _PreparedMailConversationKey? conversationKey;
    if (target.kind == _EmailTargetKind.contact) {
      if (recipientDevice == null) {
        _showSnack('该联系人还没有可用的设备公钥，无法生成正式邮箱附件包。请先扫码或导入对方设备公钥。');
        return;
      }
      conversationKey = await _ensureConversationKeyForTarget(
        userId: userId,
        target: target,
        fromAccount: fromAccount,
        toEmail: toEmail,
        material: material,
        recipientDevice: recipientDevice,
      );
      if (conversationKey == null) return;
    } else {
      final ok = await _confirmLocalDevOnlySend();
      if (!ok) return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final senderDeviceId = material.record.serverDeviceId?.isNotEmpty == true
        ? material.record.serverDeviceId!
        : material.record.keyId;
    final package = MailAttachmentPackageService().buildPackage(
      conversationId: target.targetId,
      attachmentId: _newId('mail_att'),
      fileName: file.name,
      mimeType: 'application/octet-stream',
      bytes: bytes,
      senderUserId: userId,
      senderDeviceId: senderDeviceId,
      createdAt: now,
    );
    final payloads = <MailTypedInnerPayload>[
      package.manifest,
      ...package.chunks,
    ];
    var index = 0;
    for (final payload in payloads) {
      index += 1;
      await _savePayloadTask(
        userId: userId,
        target: target,
        toEmail: toEmail,
        fromAccount: fromAccount,
        material: material,
        payload: payload,
        preview:
            '${file.name} 分片 $index/${payloads.length} (${bytes.length} bytes)',
        conversationKey: conversationKey,
      );
    }
    _invalidateTasks(target.targetId);
    setState(() => _selectedTarget = target.copyWith(emailAddress: toEmail));
    _showSnack('已生成附件邮箱包：${payloads.length} 个任务。');
  }

  Future<EmailOutboxTask> _savePayloadTask({
    required String userId,
    required _EmailTarget target,
    required String toEmail,
    required EmailAccount fromAccount,
    required dynamic material,
    required MailTypedInnerPayload payload,
    required String preview,
    ContactDeviceKeyRecord? recipientDevice,
    _PreparedMailConversationKey? conversationKey,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final codec = MailPackageCodec();
    final payloadJson = codec.canonicalJson(payload.toJson());
    final crypto = MailPayloadCryptoService();
    final security = MailPackageSecurityService(codec: codec);
    final packageId = security.newPackageId();
    final createdAtBucket = security.createdAtBucket(now);
    final conversationId = _conversationIdForPayload(payload, target.targetId);
    late MailPayloadCipherResult encryptedPayload;
    late String cipherSuite;
    late String keyHint;
    String? taskError;
    String cryptoMode = 'localDevOnly';
    if (recipientDevice != null) {
      encryptedPayload = await crypto.encryptForDevice(
        cleartext: payloadJson,
        senderUserId: userId,
        recipientUserId: recipientDevice.peerUserId,
        material: material,
        recipientDevice: recipientDevice.device,
      );
      cipherSuite = MailPayloadCryptoService.deviceCipherSuite;
      keyHint = security.keyHint(
        conversationSecret:
            'mail-device:${recipientDevice.device.keyId}:${recipientDevice.device.deviceId}',
        keyVersion: 0,
      );
      taskError = '设备公钥加密包 / ${payload.type.name} / 等待 SMTP 发送';
      cryptoMode = 'deviceKey';
    } else if (conversationKey != null) {
      encryptedPayload = await crypto.encryptWithConversationKey(
        cleartext: payloadJson,
        conversationId: conversationId,
        keyVersion: conversationKey.record.keyVersion,
        keyBytes: conversationKey.record.keyBytes,
      );
      cipherSuite = MailPayloadCryptoService.conversationKeyCipherSuite;
      keyHint = conversationKey.record.keyHint;
      taskError = '会话密钥加密包 / ${payload.type.name} / 等待 SMTP 发送';
      cryptoMode = 'deviceKey';
    } else {
      encryptedPayload = await crypto.encryptLocalDev(
        userId: userId,
        cleartext: payloadJson,
      );
      cipherSuite = MailPayloadCryptoService.localDevCipherSuite;
      keyHint = security.keyHint(
        conversationSecret: 'local-dev-only:$userId:$conversationId',
        keyVersion: 0,
      );
      taskError = 'local-dev-only / ${payload.type.name} / 等待 SMTP 发送';
    }
    final envelope = await security.signEnvelope(
      material: material,
      packageId: packageId,
      routingHint: security.routingHint(
        routingSecret: 'local-dev-only:$userId',
        conversationId: conversationId,
        epochBucket: createdAtBucket,
      ),
      keyHint: keyHint,
      createdAtBucket: createdAtBucket,
      payloadCiphertext: encryptedPayload.payloadCiphertext,
      payloadNonce: encryptedPayload.payloadNonce,
      cipherSuite: cipherSuite,
    );
    final task = EmailOutboxTask(
      id: _newId('mail_task'),
      userId: userId,
      targetType: target.kind == _EmailTargetKind.contact
          ? EmailOutboxTargetType.contact
          : EmailOutboxTargetType.customRecipient,
      targetId: target.targetId,
      toEmail: toEmail,
      fromAccountId: fromAccount.id,
      packageId: packageId,
      mailBody: codec.buildMailBody(envelope),
      status: EmailOutboxTaskStatus.ready,
      error: taskError,
      createdAt: now,
      updatedAt: now,
      innerPayloadType: payload.type.name,
      keyVersion:
          conversationKey?.record.keyVersion ?? _keyVersionForPayload(payload),
      sendOrder: _sendOrderForPayload(payload, now),
      dependencyTaskIds: _dependenciesForPayload(payload, conversationKey),
      parentKeyPackageTaskId: conversationKey?.keyPackageTaskId,
      packageRole: _roleForPayload(payload),
      conversationId: conversationId,
      plaintextPreviewLocalOnly: preview,
      cryptoModeOverride: cryptoMode,
    );
    await ref.read(emailOutboxRepositoryProvider).saveTask(task);
    return task;
  }

  Future<void> _copyLatestTask(_EmailTarget target) async {
    final tasks = await ref
        .read(emailOutboxTasksForTargetProvider(target.targetId).future);
    final visibleTasks =
        tasks.where((task) => !_isDebugOnlyTask(task)).toList();
    if (visibleTasks.isEmpty) {
      _showSnack('暂无可复制的邮件包。');
      return;
    }
    await _copyTask(visibleTasks.first);
    _showSnack('已复制最近邮件包。');
  }

  Future<void> _copyTask(EmailOutboxTask task) async {
    await Clipboard.setData(ClipboardData(text: task.mailBody));
    await ref.read(emailOutboxRepositoryProvider).markCopied(
          task.userId,
          task.id,
        );
    _invalidateTasks(task.targetId);
    _showSnack('已复制邮件正文。');
  }

  Future<void> _markManualSent(EmailOutboxTask task) async {
    await ref.read(emailOutboxRepositoryProvider).markManualSent(
          task.userId,
          task.id,
        );
    _invalidateTasks(task.targetId);
    _showSnack('已标记为手动发送。');
  }

  Future<void> _cancelTask(EmailOutboxTask task) async {
    await ref.read(emailOutboxRepositoryProvider).cancelTask(
          task.userId,
          task.id,
        );
    _invalidateTasks(task.targetId);
    _showSnack('已取消任务。');
  }

  Future<void> _restoreReady(EmailOutboxTask task) async {
    await ref.read(emailOutboxRepositoryProvider).restoreReady(
          task.userId,
          task.id,
        );
    _invalidateTasks(task.targetId);
    _showSnack('已恢复为待发送。');
  }

  Future<void> _sendTaskBySmtp(EmailOutboxTask task) async {
    if (task.error?.contains('local-dev-only') == true) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('确认发送开发密钥包？'),
          content: const Text('当前使用本地开发密钥，仅适合测试，不能用于真实安全通信。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('继续发送'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await MailSmtpSendService(
        emailRepository: ref.read(emailModeRepositoryProvider),
        outboxRepository: ref.read(emailOutboxRepositoryProvider),
      ).sendTask(userId: task.userId, taskId: task.id);
      _showSnack('SMTP 发送成功。');
    } catch (_) {
      _showSnack(_friendlyTaskError(task));
    } finally {
      _invalidateTasks(task.targetId);
      ref.invalidate(emailAccountsProvider);
    }
  }

  Future<void> _deleteTask(EmailOutboxTask task) async {
    await ref.read(emailOutboxRepositoryProvider).deleteTask(
          task.userId,
          task.id,
        );
    ref.invalidate(emailOutboxTasksProvider);
    ref.invalidate(emailOutboxTasksForTargetProvider(task.targetId));
    _showSnack('已删除邮件任务。');
  }

  Future<void> _sendOutboxQueue() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final smtp = MailSmtpSendService(
      emailRepository: ref.read(emailModeRepositoryProvider),
      outboxRepository: ref.read(emailOutboxRepositoryProvider),
    );
    final result = await EmailOutboxQueueService(
      outboxRepository: ref.read(emailOutboxRepositoryProvider),
      smtpService: smtp,
    ).sendPending(userId: userId);
    ref.invalidate(emailOutboxTasksProvider);
    _showSnack(
      '队列发送：尝试 ${result.attempted}，成功 ${result.sent}，失败 ${result.failed}，跳过 ${result.skipped}',
    );
  }

  Future<void> _pauseOutboxQueue() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await EmailOutboxQueueService(
      outboxRepository: ref.read(emailOutboxRepositoryProvider),
      smtpService: MailSmtpSendService(
        emailRepository: ref.read(emailModeRepositoryProvider),
        outboxRepository: ref.read(emailOutboxRepositoryProvider),
      ),
    ).pause(userId);
    _showSnack('已暂停邮箱发送队列。');
  }

  Future<void> _resumeOutboxQueue() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await EmailOutboxQueueService(
      outboxRepository: ref.read(emailOutboxRepositoryProvider),
      smtpService: MailSmtpSendService(
        emailRepository: ref.read(emailModeRepositoryProvider),
        outboxRepository: ref.read(emailOutboxRepositoryProvider),
      ),
    ).resume(userId);
    _showSnack('已恢复邮箱发送队列。');
  }

  Future<void> _clearOutboxHistory() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final removed = await EmailOutboxQueueService(
      outboxRepository: ref.read(emailOutboxRepositoryProvider),
      smtpService: MailSmtpSendService(
        emailRepository: ref.read(emailModeRepositoryProvider),
        outboxRepository: ref.read(emailOutboxRepositoryProvider),
      ),
    ).clearHistory(
      userId: userId,
      statuses: {EmailOutboxTaskStatus.cancelled},
    );
    ref.invalidate(emailOutboxTasksProvider);
    _showSnack('已清理 $removed 个历史任务。');
  }

  void _invalidateTasks(String targetId) {
    ref.invalidate(emailOutboxTasksProvider);
    ref.invalidate(emailOutboxTasksForTargetProvider(targetId));
  }

  Future<void> _showTaskDetails(EmailOutboxTask task) async {
    final keyPackage = await ref
        .read(emailOutboxRepositoryProvider)
        .keyPackageFor(task.userId, task);
    final relatedTasks = (await ref
            .read(emailOutboxRepositoryProvider)
            .listTasks(task.userId, targetId: task.targetId))
        .where((item) =>
            item.conversationId == task.conversationId &&
            item.keyVersion == task.keyVersion)
        .toList()
      ..sort(EmailOutboxRepository.compareSendOrder);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('邮件任务详情'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('收件邮箱：${task.toEmail}'),
              Text('发件账号：${task.fromAccountId}'),
              Text('packageId：${task.packageId}'),
              Text('packageRole：${task.packageRole.label}'),
              Text('keyVersion：${task.keyVersion ?? '-'}'),
              Text('sendOrder：${task.sendOrder}'),
              Text(
                'dependsOn：${task.dependencyTaskIds.isEmpty ? '-' : task.dependencyTaskIds.join(', ')}',
              ),
              Text(
                'keyPackage 状态：${keyPackage == null ? '-' : '${keyPackage.id} / ${keyPackage.status.label}'}',
              ),
              Text('状态：${task.status.label}'),
              Text(
                  '创建时间：${DateTime.fromMillisecondsSinceEpoch(task.createdAt)}'),
              Text(
                  '更新时间：${DateTime.fromMillisecondsSinceEpoch(task.updatedAt)}'),
              Text('cryptoMode：${task.cryptoMode}'),
              if (task.error != null && task.error!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(task.error!),
                ),
              if (relatedTasks.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('调试任务链：'),
                for (final related in relatedTasks)
                  Text(
                    '${related.packageRole.label} / ${related.status.label} / ${related.packageId}',
                  ),
              ],
              const SizedBox(height: 8),
              const Text(MailPayloadCryptoService.localDevWarning),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.of(context).pop();
              await _copyTask(task);
            },
            icon: const Icon(Icons.copy_outlined),
            label: const Text('复制邮件正文'),
          ),
        ],
      ),
    );
  }

  Future<void> _scanInbox() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final accounts = await ref.read(emailAccountsProvider.future);
    final receiveAccounts =
        accounts.where((account) => account.enabled && account.role.canReceive);
    if (receiveAccounts.isEmpty) {
      _showSnack('没有可收件邮箱账号，请先在邮箱设置中配置。');
      return;
    }
    final service = MailImapReceiveService(
      emailRepository: ref.read(emailModeRepositoryProvider),
      importStore: MailPackageImportStore(),
      conversationCache: ref.read(conversationCacheRepositoryProvider),
      identityKeyManager: ref.read(identityKeyManagerProvider),
    );
    final results = <MailImapScanResult>[];
    for (final account in receiveAccounts) {
      try {
        results.add(await service.scanAccount(
          userId: userId,
          account: account,
          limit: 20,
        ));
      } catch (error) {
        _showSnack('${account.emailAddress} 扫描失败：$error');
      }
    }
    ref.invalidate(emailAccountsProvider);
    if (!mounted) return;
    if (results.isEmpty) {
      _showSnack('未完成任何收件箱扫描。');
      return;
    }
    await _showScanResults(userId, results);
  }

  Future<void> _runAutoScanTick() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null || !mounted) return;
    final enabled = await ref
        .read(conversationLocalSettingsProvider)
        .emailModeEnabled(userId);
    if (!enabled) return;
    final results = await MailAutoScanService(
      emailRepository: ref.read(emailModeRepositoryProvider),
      importStore: MailPackageImportStore(),
      conversationCache: ref.read(conversationCacheRepositoryProvider),
      identityKeyManager: ref.read(identityKeyManagerProvider),
    ).scanDueAccounts(userId);
    if (!mounted || results.isEmpty) return;
    ref.invalidate(emailAccountsProvider);
    final found = results.fold<int>(
      0,
      (value, result) => value + (result.scanResult?.foundPackages ?? 0),
    );
    final applicable = results.fold<int>(
      0,
      (value, result) => value + (result.scanResult?.applicableMessages ?? 0),
    );
    final paused = results.where((result) => result.paused).length;
    if (found > 0 || paused > 0) {
      _showSnack(
        '邮箱自动扫描：发现 $found 个包，可写入 $applicable 个；暂停账号 $paused 个。',
      );
    }
  }

  Future<void> _showScanResults(
    String userId,
    List<MailImapScanResult> results,
  ) async {
    final service = MailImapReceiveService(
      emailRepository: ref.read(emailModeRepositoryProvider),
      importStore: MailPackageImportStore(),
      conversationCache: ref.read(conversationCacheRepositoryProvider),
      identityKeyManager: ref.read(identityKeyManagerProvider),
    );
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            const ListTile(
              leading: Icon(Icons.mark_email_read_outlined),
              title: Text('收件箱扫描结果'),
              subtitle: Text('可解密的消息可以写入邮箱聊天。底层密钥包会自动处理。'),
            ),
            for (final scan in results) ...[
              ListTile(
                title: Text(scan.account.emailAddress),
                subtitle: Text(
                  '扫描 ${scan.scannedMessages} 封 / 发现 ${scan.foundPackages} 个包 / '
                  '重复 ${scan.duplicatePackages} / 可解密 ${scan.decryptedPackages} / '
                  '失败 ${scan.decryptFailed} / 可写入 ${scan.applicableMessages}',
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '附件 ${scan.attachmentPackages} / 回执 ${scan.receiptPackages} / '
                  '撤回 ${scan.revokePackages} / 重传 ${scan.resendRequestPackages}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              for (final result in scan.results)
                if (!_hideScanResult(result))
                  ListTile(
                    leading: Icon(
                      result.canApply
                          ? Icons.download_done_outlined
                          : Icons.info_outline,
                    ),
                    title: Text(_scanResultTitle(result)),
                    subtitle: Text(
                      _scanResultSubtitle(result),
                    ),
                    trailing: _scanResultAction(
                          context: context,
                          userId: userId,
                          scan: scan,
                          result: result,
                          service: service,
                        ) ??
                        (result.canApply
                            ? FilledButton(
                                onPressed: () async {
                                  final applied = await service.applyScanResult(
                                    userId: userId,
                                    result: result,
                                    localDevOnly: true,
                                  );
                                  if (!context.mounted) return;
                                  Navigator.of(context).pop();
                                  if (!mounted) return;
                                  _showSnack(applied.message ?? '已写入聊天。');
                                },
                                child: const Text('写入聊天'),
                              )
                            : null),
                  ),
            ],
          ],
        ),
      ),
    );
  }

  Widget? _scanResultAction({
    required BuildContext context,
    required String userId,
    required MailImapScanResult scan,
    required MailImapPackageResult result,
    required MailImapReceiveService service,
  }) {
    final payload = result.payload;
    if (payload is MailMessageInnerPayload && result.canApply) {
      return FilledButton(
        onPressed: () => _applyMessageScanResult(
          sheetContext: context,
          userId: userId,
          scan: scan,
          result: result,
          service: service,
          payload: payload,
        ),
        child: const Text('写入聊天'),
      );
    }
    if (payload is MailAttachmentManifestInnerPayload ||
        payload is MailAttachmentChunkInnerPayload) {
      return FilledButton(
        onPressed: () => _importAttachmentScanResult(
          sheetContext: context,
          userId: userId,
          result: result,
          payload: payload as MailTypedInnerPayload,
        ),
        child: const Text('聚合附件'),
      );
    }
    if (payload is MailReceiptInnerPayload) {
      return FilledButton(
        onPressed: () => _applyReceiptScanResult(
          sheetContext: context,
          userId: userId,
          result: result,
          payload: payload,
        ),
        child: const Text('应用回执'),
      );
    }
    if (payload is MailRevokeInnerPayload) {
      return FilledButton(
        onPressed: () => _applyRevokeScanResult(
          sheetContext: context,
          userId: userId,
          result: result,
          payload: payload,
        ),
        child: const Text('应用撤回'),
      );
    }
    if (payload is MailResendRequestInnerPayload) {
      return FilledButton(
        onPressed: () => _handleResendRequestScanResult(
          sheetContext: context,
          userId: userId,
          payload: payload,
        ),
        child: const Text('生成重传'),
      );
    }
    return null;
  }

  bool _hideScanResult(MailImapPackageResult result) {
    final payload = result.payload;
    return payload is MailKeyPackageInnerPayload ||
        payload is MailKeyCrossCheckInnerPayload ||
        payload is MailAttachmentChunkInnerPayload ||
        result.status == MailPackageImportStatus.duplicatePackage;
  }

  String _scanResultTitle(MailImapPackageResult result) {
    final payload = result.payload;
    if (payload is MailMessageInnerPayload) return '收到一条邮箱消息';
    if (payload is MailAttachmentManifestInnerPayload) return '收到一个附件';
    if (payload is MailReceiptInnerPayload) return '收到发送回执';
    if (payload is MailRevokeInnerPayload) return '收到撤回请求';
    if (payload is MailResendRequestInnerPayload) return '收到重传请求';
    if (result.status == MailPackageImportStatus.decryptFailed) {
      return '无法解密';
    }
    if (result.status == MailPackageImportStatus.invalidEnvelope) {
      return '无法识别邮件包';
    }
    return '邮箱包';
  }

  String _scanResultSubtitle(MailImapPackageResult result) {
    final payload = result.payload;
    if (payload is MailMessageInnerPayload) {
      return result.canApply ? '可写入聊天' : '无法匹配本地会话';
    }
    if (payload is MailAttachmentManifestInnerPayload) {
      return '附件信息已收到，可继续等待分片';
    }
    if (payload is MailReceiptInnerPayload) return '可更新发送状态';
    if (payload is MailRevokeInnerPayload) return '可标记消息已撤回';
    if (payload is MailResendRequestInnerPayload) return '可生成重传任务';
    if (result.status == MailPackageImportStatus.decryptFailed) {
      return '无法解密，请确认对方密钥是否正确';
    }
    if (result.status == MailPackageImportStatus.invalidEnvelope) {
      return '加密包格式错误';
    }
    return '已处理';
  }

  Future<void> _applyMessageScanResult({
    required BuildContext sheetContext,
    required String userId,
    required MailImapScanResult scan,
    required MailImapPackageResult result,
    required MailImapReceiveService service,
    required MailMessageInnerPayload payload,
  }) async {
    final applied = await service.applyScanResult(
      userId: userId,
      result: result,
      localDevOnly: true,
    );
    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    if (!mounted) return;
    var message = applied.message ?? '已写入聊天。';
    if (applied.applied) {
      final receiptCreated = await _maybeCreateReceiptTask(
        userId: userId,
        scan: scan,
        canonicalHash: result.canonicalHash ?? result.packageId,
        payload: payload,
      );
      final resendCreated = await _maybeCreateMissingResendTask(
        userId: userId,
        scan: scan,
        payload: payload,
      );
      if (receiptCreated) message = '$message 已生成回执待发送。';
      if (resendCreated) message = '$message 检测到缺包，已生成重传请求。';
    }
    ref.invalidate(emailOutboxTasksProvider);
    _showSnack(message);
  }

  Future<bool> _maybeCreateReceiptTask({
    required String userId,
    required MailImapScanResult scan,
    required String canonicalHash,
    required MailMessageInnerPayload payload,
  }) async {
    final mode = await ref
        .read(conversationLocalSettingsProvider)
        .mailReceiptMode(userId);
    if (mode == MailReceiptMode.off) return false;
    final material = await ref.read(identityKeyManagerProvider).readMaterial();
    if (material == null) return false;
    final accounts = await ref.read(emailAccountsProvider.future);
    final sendAccounts = accounts
        .where((account) => account.enabled && account.role.canSend)
        .toList(growable: false);
    if (sendAccounts.isEmpty) return false;
    final senderDeviceId = material.record.serverDeviceId?.isNotEmpty == true
        ? material.record.serverDeviceId!
        : material.record.keyId;
    final receipt = MailReceiptFlowService(
      cache: ref.read(conversationCacheRepositoryProvider),
      importStore: MailPackageImportStore(),
    ).buildReceiptForMessage(
      message: payload,
      receivedEnvelopeHash: canonicalHash,
      receiverUserId: userId,
      receiverDeviceId: senderDeviceId,
    );
    final fromAccount = sendAccounts.firstWhere(
      (account) => account.isDefaultSender,
      orElse: () => sendAccounts.first,
    );
    await _savePayloadTask(
      userId: userId,
      target: _EmailTarget.customRecipient(
        targetId: payload.conversationId,
        title: '安全收据',
        emailAddress: scan.account.emailAddress,
      ),
      toEmail: scan.account.emailAddress,
      fromAccount: fromAccount,
      material: material,
      payload: receipt,
      preview: 'receipt seq:${payload.messageSeq}',
    );
    return true;
  }

  Future<bool> _maybeCreateMissingResendTask({
    required String userId,
    required MailImapScanResult scan,
    required MailMessageInnerPayload payload,
  }) async {
    final messages = await ref
        .read(conversationCacheRepositoryProvider)
        .readMessages(userId, payload.conversationId);
    final seqs = <int>[];
    for (final message in messages) {
      final seq = _messageSeq(message.headerJson);
      if (seq != null && seq > 0) seqs.add(seq);
    }
    if (seqs.isEmpty) return false;
    seqs.sort();
    final previous = seqs.where((seq) => seq < payload.messageSeq).lastOrNull;
    if (previous == null) return false;
    final gap = payload.messageSeq - previous;
    if (gap <= 1 || gap > 100) return false;
    final missing = [
      for (var seq = previous + 1; seq < payload.messageSeq; seq += 1) seq,
    ];
    if (missing.isEmpty) return false;
    final material = await ref.read(identityKeyManagerProvider).readMaterial();
    if (material == null) return false;
    final accounts = await ref.read(emailAccountsProvider.future);
    final sendAccounts = accounts
        .where((account) => account.enabled && account.role.canSend)
        .toList(growable: false);
    if (sendAccounts.isEmpty) return false;
    final fromAccount = sendAccounts.firstWhere(
      (account) => account.isDefaultSender,
      orElse: () => sendAccounts.first,
    );
    final senderDeviceId = material.record.serverDeviceId?.isNotEmpty == true
        ? material.record.serverDeviceId!
        : material.record.keyId;
    final request = MailResendFlowService(
      outboxRepository: ref.read(emailOutboxRepositoryProvider),
    ).buildResendRequest(
      conversationId: payload.conversationId,
      missingSeq: missing,
      requesterDeviceId: senderDeviceId,
    );
    await _savePayloadTask(
      userId: userId,
      target: _EmailTarget.customRecipient(
        targetId: payload.conversationId,
        title: '缺包重传请求',
        emailAddress: scan.account.emailAddress,
      ),
      toEmail: scan.account.emailAddress,
      fromAccount: fromAccount,
      material: material,
      payload: request,
      preview: 'resend missing:${missing.join(',')}',
    );
    return true;
  }

  Future<void> _importAttachmentScanResult({
    required BuildContext sheetContext,
    required String userId,
    required MailImapPackageResult result,
    required MailTypedInnerPayload payload,
  }) async {
    final store = MailAttachmentImportStore(
      cache: ref.read(conversationCacheRepositoryProvider),
    );
    MailAttachmentImportProgress progress;
    String senderUserId = 'unknown-email-sender';
    String senderDeviceId = 'unknown-email-device';
    String attachmentId;
    if (payload is MailAttachmentManifestInnerPayload) {
      attachmentId = payload.attachmentId;
      senderUserId = payload.senderUserId;
      senderDeviceId = payload.senderDeviceId;
      progress = await store.saveManifest(userId: userId, manifest: payload);
    } else if (payload is MailAttachmentChunkInnerPayload) {
      attachmentId = payload.attachmentId;
      senderDeviceId = payload.senderDeviceId;
      progress = await store.saveChunk(userId: userId, chunk: payload);
    } else {
      return;
    }
    final assembled = await store.assembleAndWriteToChat(
      userId: userId,
      attachmentId: attachmentId,
      packageId: result.packageId,
      senderUserId: senderUserId,
      senderDeviceId: senderDeviceId,
    );
    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    if (!mounted) return;
    if (assembled.complete) {
      _showSnack('附件已重组并写入聊天。');
    } else {
      final missing = assembled.missingIndexes.isNotEmpty
          ? assembled.missingIndexes.join(',')
          : progress.missingIndexes.join(',');
      _showSnack('附件分片已缓存，缺少 ${assembled.missingIndexes.length} 个分片：$missing');
    }
  }

  Future<void> _applyReceiptScanResult({
    required BuildContext sheetContext,
    required String userId,
    required MailImapPackageResult result,
    required MailReceiptInnerPayload payload,
  }) async {
    final applied = await MailReceiptFlowService(
      cache: ref.read(conversationCacheRepositoryProvider),
      importStore: MailPackageImportStore(),
    ).applyReceipt(
      userId: userId,
      packageId: result.packageId,
      canonicalHash: result.canonicalHash ?? result.packageId,
      payload: payload,
    );
    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    if (!mounted) return;
    _showSnack(applied ? '回执已应用到聊天状态。' : '回执目标消息不存在或已处理。');
  }

  Future<void> _applyRevokeScanResult({
    required BuildContext sheetContext,
    required String userId,
    required MailImapPackageResult result,
    required MailRevokeInnerPayload payload,
  }) async {
    final revokerUserId = await _senderUserIdForSeq(
      userId,
      payload.conversationId,
      payload.targetSeq,
    );
    final applied = await MailRevokeFlowService(
      cache: ref.read(conversationCacheRepositoryProvider),
      importStore: MailPackageImportStore(),
    ).applyRevoke(
      userId: userId,
      packageId: result.packageId,
      canonicalHash: result.canonicalHash ?? result.packageId,
      payload: payload,
      revokerUserId: revokerUserId ?? '',
    );
    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    if (!mounted) return;
    _showSnack(
      applied.applied ? '撤回已应用。' : applied.message,
    );
  }

  Future<void> _handleResendRequestScanResult({
    required BuildContext sheetContext,
    required String userId,
    required MailResendRequestInnerPayload payload,
  }) async {
    final count = await MailResendFlowService(
      outboxRepository: ref.read(emailOutboxRepositoryProvider),
    ).rebuildTasksForRequest(userId: userId, request: payload);
    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    if (!mounted) return;
    ref.invalidate(emailOutboxTasksProvider);
    _showSnack(count > 0 ? '已生成 $count 个重传任务。' : '没有找到可重传的本地邮件包。');
  }

  Future<bool> _confirmLocalDevOnlySend() async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('仅生成本地开发密钥包？'),
            content: const Text(
              '自定义邮箱对象没有联系人设备公钥。继续后只会生成 local-dev-only 测试包，不能用于真实安全通信。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('继续生成测试包'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<ContactDeviceKeyRecord?> _recipientDeviceForTarget(
    String userId,
    _EmailTarget target,
  ) {
    if (target.kind != _EmailTargetKind.contact) {
      return Future.value(null);
    }
    return ContactDeviceKeyStore().firstUsable(userId, target.targetId);
  }

  Future<_PreparedMailConversationKey?> _ensureConversationKeyForTarget({
    required String userId,
    required _EmailTarget target,
    required EmailAccount fromAccount,
    required String toEmail,
    required dynamic material,
    required ContactDeviceKeyRecord recipientDevice,
  }) async {
    final store = MailConversationKeyStore();
    final existing = await store.readLatest(userId, target.targetId);
    if (existing != null) {
      final tasks = await ref
          .read(emailOutboxRepositoryProvider)
          .listTasks(userId, targetId: target.targetId);
      final keyTasks = tasks
          .where((task) =>
              task.conversationId == target.targetId &&
              task.keyVersion == existing.keyVersion &&
              (task.packageRole == EmailOutboxPackageRole.keyPackage ||
                  task.packageRole == EmailOutboxPackageRole.keyCrossCheck))
          .toList()
        ..sort(EmailOutboxRepository.compareSendOrder);
      return _PreparedMailConversationKey(
        record: existing,
        keyPackageTaskId: keyTasks
            .where(
                (task) => task.packageRole == EmailOutboxPackageRole.keyPackage)
            .firstOrNull
            ?.id,
        dependencyTaskIds: keyTasks
            .where((task) => task.status != EmailOutboxTaskStatus.sent)
            .map((task) => task.id)
            .toList(growable: false),
      );
    }

    const keyVersion = 1;
    final messageCrypto = MessageCryptoService(
      identityKeyManager: ref.read(identityKeyManagerProvider),
      groupKeyStore: ref.read(groupKeyStoreProvider),
    );
    final envelopes = await messageCrypto.createGroupKeyEnvelopes(
      conversationId: target.targetId,
      keyVersion: keyVersion,
      senderUserId: userId,
      members: [
        ConversationMemberKeys(
          userId: recipientDevice.peerUserId,
          displayName: target.title,
          devices: [recipientDevice.device],
        ),
      ],
    );
    if (envelopes.isEmpty) {
      _showSnack('无法为该联系人设备生成邮箱密钥包。');
      return null;
    }
    final groupKey = await ref.read(groupKeyStoreProvider).read(
          conversationId: target.targetId,
          keyVersion: keyVersion,
        );
    if (groupKey == null) {
      _showSnack('邮箱会话密钥生成失败。');
      return null;
    }
    final security = MailPackageSecurityService();
    final keyHint = security.keyHint(
      conversationSecret: 'mail-group:${groupKey.keyBytes}',
      keyVersion: keyVersion,
    );
    final senderDeviceId = material.record.serverDeviceId?.isNotEmpty == true
        ? material.record.serverDeviceId
        : material.record.keyId;
    final record = MailConversationKeyRecord(
      userId: userId,
      conversationId: target.targetId,
      keyVersion: keyVersion,
      keyHint: keyHint,
      keyBytes: groupKey.keyBytes,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      source: 'deviceKeyPackage',
      senderDeviceId: senderDeviceId,
      recipientDeviceId: recipientDevice.device.deviceId,
    );
    await store.write(record);

    final envelope = envelopes.first;
    final keyPackageId = _newId('mail_keypkg');
    final keyTask = await _savePayloadTask(
      userId: userId,
      target: target,
      toEmail: toEmail,
      fromAccount: fromAccount,
      material: material,
      payload: MailKeyPackageInnerPayload(
        conversationId: target.targetId,
        conversationEpoch: keyVersion,
        keyPackageId: keyPackageId,
        encryptedKeyEnvelope: envelope.encryptedGroupKey,
        recipientDeviceId: envelope.recipientDeviceId,
        senderDeviceId: senderDeviceId,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
      preview: 'keyPackage v$keyVersion -> ${recipientDevice.device.deviceId}',
      recipientDevice: recipientDevice,
    );
    final preparedForCrossCheck = _PreparedMailConversationKey(
      record: record,
      keyPackageTaskId: keyTask.id,
      dependencyTaskIds: [keyTask.id],
    );
    final crossCheckTask = await _savePayloadTask(
      userId: userId,
      target: target,
      toEmail: toEmail,
      fromAccount: fromAccount,
      material: material,
      payload: MailKeyCrossCheckInnerPayload(
        conversationId: target.targetId,
        keyPackageId: keyPackageId,
        keyPackageHash: 'sha256:${crypto.sha256.convert(
          utf8.encode(envelope.encryptedGroupKey),
        )}',
        crossCheckChannel: fromAccount.emailAddress,
        senderDeviceId: senderDeviceId,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
      preview: 'keyCrossCheck $keyPackageId',
      conversationKey: preparedForCrossCheck,
    );
    return _PreparedMailConversationKey(
      record: record,
      keyPackageTaskId: keyTask.id,
      dependencyTaskIds: [keyTask.id, crossCheckTask.id],
    );
  }

  int? _messageSeq(String headerJson) {
    try {
      final decoded = jsonDecode(headerJson);
      if (decoded is Map<String, dynamic>) {
        return int.tryParse(decoded['messageSeq']?.toString() ?? '');
      }
    } catch (_) {
      // Ignore malformed cached headers.
    }
    return null;
  }

  Future<String?> _senderUserIdForSeq(
    String userId,
    String conversationId,
    int seq,
  ) async {
    final messages = await ref
        .read(conversationCacheRepositoryProvider)
        .readMessages(userId, conversationId);
    for (final message in messages) {
      if (_messageSeq(message.headerJson) == seq) return message.senderUserId;
    }
    return null;
  }

  Future<String?> _resolveTargetEmail(_EmailTarget target) async {
    if (target.kind == _EmailTargetKind.customRecipient) {
      return target.emailAddress;
    }
    final emails =
        await ref.read(contactEmailAddressesProvider(target.targetId).future);
    final sendable = emails
        .where((email) =>
            !email.disabled &&
            email.canSendToThisAddress &&
            email.email.trim().isNotEmpty)
        .toList(growable: false);
    if (sendable.isEmpty) {
      _showSnack('该联系人没有可发送邮箱，请先在联系人邮箱资料中添加。');
      return null;
    }
    final defaults =
        sendable.where((email) => email.isDefaultSendTarget).toList();
    if (defaults.length == 1) return defaults.single.email;
    if (sendable.length == 1) return sendable.single.email;
    if (!mounted) return null;
    final selected = await showModalBottomSheet<ContactEmailAddress>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('选择发送目标邮箱'),
              subtitle: Text('联系人有多个可发送邮箱，发送前需要确认。'),
            ),
            for (final email in sendable)
              ListTile(
                leading: Icon(
                  email.verified
                      ? Icons.verified_outlined
                      : Icons.warning_amber_outlined,
                ),
                title: Text(email.email),
                subtitle: Text([
                  if (email.remark.trim().isNotEmpty) email.remark,
                  if (email.isDefaultSendTarget) '默认发送目标',
                  email.verified ? '已验证' : '未验证',
                ].join(' / ')),
                onTap: () => Navigator.of(context).pop(email),
              ),
          ],
        ),
      ),
    );
    return selected?.email;
  }

  Future<void> _addRecipient() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final emailController = TextEditingController();
    final remarkController = TextEditingController();
    final result = await showModalBottomSheet<EmailRecipient>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final bottom = MediaQuery.viewInsetsOf(context).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: '收件人邮箱'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: remarkController,
                decoration: const InputDecoration(labelText: '备注'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final email = emailController.text.trim();
                  if (email.isEmpty || !email.contains('@')) return;
                  final now = DateTime.now().millisecondsSinceEpoch;
                  Navigator.of(context).pop(
                    EmailRecipient(
                      id: _newId('mail_recipient'),
                      userId: userId,
                      emailAddress: email,
                      remark: remarkController.text.trim(),
                      createdAt: now,
                      updatedAt: now,
                    ),
                  );
                },
                child: const Text('保存收件人'),
              ),
            ],
          ),
        );
      },
    );
    emailController.dispose();
    remarkController.dispose();
    if (result == null) return;
    await ref.read(emailModeRepositoryProvider).saveRecipient(result);
    ref.invalidate(emailRecipientsProvider);
  }

  String _newId(String prefix) {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${prefix}_$hex';
  }

  String _preview(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= 80) return compact;
    return '${compact.substring(0, 80)}...';
  }

  EmailOutboxPackageRole _roleForPayload(MailTypedInnerPayload payload) {
    return switch (payload) {
      MailKeyPackageInnerPayload() => EmailOutboxPackageRole.keyPackage,
      MailKeyCrossCheckInnerPayload() => EmailOutboxPackageRole.keyCrossCheck,
      MailMessageInnerPayload() => EmailOutboxPackageRole.message,
      MailAttachmentManifestInnerPayload() =>
        EmailOutboxPackageRole.attachmentManifest,
      MailAttachmentChunkInnerPayload() =>
        EmailOutboxPackageRole.attachmentChunk,
      MailReceiptInnerPayload() => EmailOutboxPackageRole.receipt,
      MailResendRequestInnerPayload() => EmailOutboxPackageRole.resendRequest,
      MailRevokeInnerPayload() => EmailOutboxPackageRole.revoke,
      _ => EmailOutboxPackageRole.other,
    };
  }

  int _sendOrderForPayload(MailTypedInnerPayload payload, int fallback) {
    final role = _roleForPayload(payload);
    return fallback + role.priority;
  }

  int? _keyVersionForPayload(MailTypedInnerPayload payload) {
    return switch (payload) {
      MailMessageInnerPayload(:final keyVersion) => keyVersion,
      MailKeyPackageInnerPayload(:final conversationEpoch) => conversationEpoch,
      _ => null,
    };
  }

  List<String> _dependenciesForPayload(
    MailTypedInnerPayload payload,
    _PreparedMailConversationKey? conversationKey,
  ) {
    if (conversationKey == null) return const [];
    final role = _roleForPayload(payload);
    if (role == EmailOutboxPackageRole.keyPackage) return const [];
    if (role == EmailOutboxPackageRole.keyCrossCheck) {
      final keyTaskId = conversationKey.keyPackageTaskId;
      return keyTaskId == null ? const [] : [keyTaskId];
    }
    return conversationKey.dependencyTaskIds;
  }

  String _conversationIdForPayload(
    MailTypedInnerPayload payload,
    String fallback,
  ) {
    return switch (payload) {
      MailMessageInnerPayload(:final conversationId) => conversationId,
      MailReceiptInnerPayload(:final conversationId) => conversationId,
      MailKeyCrossCheckInnerPayload(:final conversationId) => conversationId,
      MailKeyPackageInnerPayload(:final conversationId) => conversationId,
      MailResendRequestInnerPayload(:final conversationId) => conversationId,
      MailRevokeInnerPayload(:final conversationId) => conversationId,
      MailAttachmentManifestInnerPayload(:final conversationId) =>
        conversationId,
      MailAttachmentChunkInnerPayload(:final conversationId) => conversationId,
      _ => fallback,
    };
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _EmailModeDisabledView extends StatelessWidget {
  const _EmailModeDisabledView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('邮箱')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.alternate_email_outlined, size: 48),
              const SizedBox(height: 16),
              Text('邮箱模式未启用', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('请先在邮箱模式设置中开启后再使用邮箱工作台。'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/chats'),
                child: const Text('返回聊天'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmailTargetList extends ConsumerWidget {
  const _EmailTargetList({
    required this.accounts,
    required this.recipients,
    required this.contacts,
    required this.onAddRecipient,
    required this.onSelectTarget,
  });

  final AsyncValue<List<EmailAccount>> accounts;
  final AsyncValue<List<EmailRecipient>> recipients;
  final AsyncValue<List<ContactEntry>> contacts;
  final VoidCallback onAddRecipient;
  final ValueChanged<_EmailTarget> onSelectTarget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        _EmailStatusHeader(accounts: accounts),
        const SizedBox(height: 12),
        SettingsGroup(
          title: '联系人',
          children: contacts.when(
            data: (items) {
              if (items.isEmpty) {
                return const [
                  SettingsRow(
                    title: '暂无联系人',
                    subtitle: '添加联系人后，可在这里选择邮箱发送对象。',
                    leading: Icon(Icons.contacts_outlined),
                  ),
                ];
              }
              return [
                for (final contact in items)
                  _ContactEmailTargetTile(
                    contact: contact,
                    onTap: onSelectTarget,
                  ),
              ];
            },
            loading: () => const [
              ListTile(title: Text('正在加载联系人...')),
            ],
            error: (error, _) => [
              ListTile(title: Text('联系人加载失败：$error')),
            ],
          ),
        ),
        SettingsGroup(
          title: '自定义邮箱',
          children: [
            SettingsRow(
              title: '添加自定义收件人',
              subtitle: '用于临时邮箱对象，不会和联系人邮箱混在一起。',
              leading: const Icon(Icons.add_circle_outline),
              onTap: onAddRecipient,
            ),
            ...recipients.when(
              data: (items) {
                if (items.isEmpty) {
                  return const [
                    SettingsRow(
                      title: '暂无自定义收件人',
                      subtitle: '可以直接添加一个邮箱地址生成邮件包。',
                      leading: Icon(Icons.alternate_email_outlined),
                    ),
                  ];
                }
                return [
                  for (final recipient in items)
                    _CustomEmailTargetTile(
                      recipient: recipient,
                      onTap: onSelectTarget,
                    ),
                ];
              },
              loading: () => const [
                ListTile(title: Text('正在加载自定义邮箱...')),
              ],
              error: (error, _) => [
                ListTile(title: Text('自定义邮箱加载失败：$error')),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _EmailStatusHeader extends StatelessWidget {
  const _EmailStatusHeader({required this.accounts});

  final AsyncValue<List<EmailAccount>> accounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: accounts.when(
          data: (items) {
            final enabled = items.where((account) => account.enabled).toList();
            final sendCount =
                enabled.where((account) => account.role.canSend).length;
            final receiveCount =
                enabled.where((account) => account.role.canReceive).length;
            return Row(
              children: [
                const Icon(Icons.alternate_email_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('邮箱模式状态', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        '${items.length} 个账号，$sendCount 个可发件，$receiveCount 个可收件',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
          loading: () => const Text('正在读取邮箱账号状态...'),
          error: (error, _) => Text('邮箱账号状态读取失败：$error'),
        ),
      ),
    );
  }
}

class _ContactEmailTargetTile extends ConsumerWidget {
  const _ContactEmailTargetTile({
    required this.contact,
    required this.onTap,
  });

  final ContactEntry contact;
  final ValueChanged<_EmailTarget> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emails = ref.watch(contactEmailAddressesProvider(contact.id));
    final tasks = ref.watch(emailOutboxTasksForTargetProvider(contact.id));
    return emails.when(
      data: (items) {
        final active = items.where((item) => !item.disabled).toList();
        final sendable =
            active.where((item) => item.canSendToThisAddress).toList();
        ContactEmailAddress? defaultEmail;
        for (final item in sendable) {
          if (item.isDefaultSendTarget) {
            defaultEmail = item;
            break;
          }
        }
        defaultEmail ??= sendable.isNotEmpty ? sendable.first : null;
        final latest = _latestVisibleTask(tasks.valueOrNull);
        return ListTile(
          leading: CircleAvatar(child: Text(_avatarText(contact.title))),
          title: Text(contact.title),
          subtitle: Text(
            [
              latest?.plaintextPreviewLocalOnly ??
                  defaultEmail?.email ??
                  '${active.length} 个绑定邮箱',
              if (latest != null) _friendlyTaskStatus(latest),
            ].join(' / '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                latest == null ? '' : _shortTime(latest.updatedAt),
                style: Theme.of(context).textTheme.labelSmall,
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
          onTap: () => onTap(
            _EmailTarget.contact(
              targetId: contact.id,
              title: contact.title,
              emailAddress: defaultEmail?.email,
            ),
          ),
        );
      },
      loading: () => ListTile(
        leading: CircleAvatar(child: Text(_avatarText(contact.title))),
        title: Text(contact.title),
        subtitle: const Text('正在读取联系人邮箱...'),
      ),
      error: (error, _) => ListTile(
        leading: CircleAvatar(child: Text(_avatarText(contact.title))),
        title: Text(contact.title),
        subtitle: Text('联系人邮箱读取失败：$error'),
      ),
    );
  }
}

class _CustomEmailTargetTile extends ConsumerWidget {
  const _CustomEmailTargetTile({
    required this.recipient,
    required this.onTap,
  });

  final EmailRecipient recipient;
  final ValueChanged<_EmailTarget> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(emailOutboxTasksForTargetProvider(recipient.id));
    final latest = _latestVisibleTask(tasks.valueOrNull);
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.alternate_email_outlined)),
      title: Text(recipient.title),
      subtitle: Text(
        [
          recipient.emailAddress,
          if (latest != null) _friendlyTaskStatus(latest),
        ].join(' / '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            latest == null ? '' : _shortTime(latest.updatedAt),
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: () => onTap(
        _EmailTarget.customRecipient(
          targetId: recipient.id,
          title: recipient.title,
          emailAddress: recipient.emailAddress,
        ),
      ),
    );
  }
}

class _EmailThreadView extends ConsumerWidget {
  const _EmailThreadView({
    required this.target,
    required this.controller,
    required this.onSubmit,
    required this.onCopyLatestTask,
    required this.onDeleteTask,
    required this.onCopyTask,
    required this.onManualSent,
    required this.onCancelTask,
    required this.onRestoreReady,
    required this.onSendTask,
    required this.onShowDetails,
    required this.onAttachFile,
  });

  final _EmailTarget target;
  final TextEditingController controller;
  final VoidCallback onSubmit;
  final ValueChanged<_EmailTarget> onCopyLatestTask;
  final ValueChanged<EmailOutboxTask> onDeleteTask;
  final ValueChanged<EmailOutboxTask> onCopyTask;
  final ValueChanged<EmailOutboxTask> onManualSent;
  final ValueChanged<EmailOutboxTask> onCancelTask;
  final ValueChanged<EmailOutboxTask> onRestoreReady;
  final ValueChanged<EmailOutboxTask> onSendTask;
  final ValueChanged<EmailOutboxTask> onShowDetails;
  final VoidCallback onAttachFile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(emailOutboxTasksForTargetProvider(target.targetId));
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                elevation: 0,
                child: ListTile(
                  leading: Icon(
                    target.kind == _EmailTargetKind.contact
                        ? Icons.person_outline
                        : Icons.alternate_email_outlined,
                  ),
                  title: Text(target.title),
                  subtitle: Text(target.emailAddress ?? '发送前将选择目标邮箱'),
                ),
              ),
              const SizedBox(height: 12),
              ...tasks.when(
                data: (items) {
                  final visibleItems = items
                      .where((task) => !_isDebugOnlyTask(task))
                      .toList(growable: false);
                  return [
                    FutureBuilder<List<_EmailImportedBubble>>(
                      future: _loadImportedBubbles(ref),
                      builder: (context, snapshot) {
                        final imported = snapshot.data ?? const [];
                        final children = <Widget>[
                          for (final bubble in imported)
                            _ImportedEmailBubble(bubble: bubble),
                          for (final task in visibleItems)
                            _EmailTaskCard(
                              task: task,
                              allTasks: items,
                              onCopy: onCopyTask,
                              onManualSent: onManualSent,
                              onCancel: onCancelTask,
                              onRestoreReady: onRestoreReady,
                              onSend: onSendTask,
                              onShowDetails: onShowDetails,
                              onDelete: onDeleteTask,
                            ),
                        ];
                        if (children.isEmpty) {
                          return const Card(
                            elevation: 0,
                            child: ListTile(
                              leading: Icon(Icons.chat_bubble_outline),
                              title: Text('暂无邮件消息'),
                              subtitle: Text('从底部输入内容后会显示为邮件聊天气泡。'),
                            ),
                          );
                        }
                        return Column(children: children);
                      },
                    ),
                  ];
                },
                loading: () => const [
                  Center(child: CircularProgressIndicator()),
                ],
                error: (error, _) => [
                  Card(
                    elevation: 0,
                    child: ListTile(title: Text('任务加载失败：$error')),
                  ),
                ],
              ),
            ],
          ),
        ),
        _EmailCommandInput(
          controller: controller,
          onSubmit: onSubmit,
          onCopyLatest: () => onCopyLatestTask(target),
          onAttachFile: onAttachFile,
        ),
      ],
    );
  }

  Future<List<_EmailImportedBubble>> _loadImportedBubbles(WidgetRef ref) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return const [];
    final cache = ref.read(conversationCacheRepositoryProvider);
    final messages = await cache.readMessages(userId, target.targetId);
    final plaintext = await cache.readPlaintextIndex(userId, target.targetId);
    final bubbles = <_EmailImportedBubble>[];
    for (final message in messages) {
      Map<String, dynamic> header = const {};
      try {
        final decoded = jsonDecode(message.headerJson);
        if (decoded is Map<String, dynamic>) header = decoded;
      } catch (_) {}
      if (header['source'] != 'email_import' &&
          header['kind'] != 'email-import') {
        continue;
      }
      bubbles.add(
        _EmailImportedBubble(
          text: plaintext[message.id] ?? '无法显示内容',
          createdAt: message.createdAt.millisecondsSinceEpoch,
          isMine: message.senderUserId == userId,
          isRecalled: message.isRecalled,
        ),
      );
    }
    bubbles.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return bubbles;
  }
}

class _EmailImportedBubble {
  const _EmailImportedBubble({
    required this.text,
    required this.createdAt,
    required this.isMine,
    required this.isRecalled,
  });

  final String text;
  final int createdAt;
  final bool isMine;
  final bool isRecalled;
}

class _ImportedEmailBubble extends StatelessWidget {
  const _ImportedEmailBubble({required this.bubble});

  final _EmailImportedBubble bubble;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: bubble.isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.72,
        ),
        child: Card(
          elevation: 0,
          color: bubble.isMine
              ? Theme.of(context).colorScheme.primaryContainer
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: bubble.isMine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Text(bubble.isRecalled ? '消息已撤回' : bubble.text),
                const SizedBox(height: 4),
                Text(
                  _shortTime(bubble.createdAt),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmailTaskCard extends StatelessWidget {
  const _EmailTaskCard({
    required this.task,
    required this.allTasks,
    required this.onCopy,
    required this.onManualSent,
    required this.onCancel,
    required this.onRestoreReady,
    required this.onSend,
    required this.onShowDetails,
    required this.onDelete,
  });

  final EmailOutboxTask task;
  final List<EmailOutboxTask> allTasks;
  final ValueChanged<EmailOutboxTask> onCopy;
  final ValueChanged<EmailOutboxTask> onManualSent;
  final ValueChanged<EmailOutboxTask> onCancel;
  final ValueChanged<EmailOutboxTask> onRestoreReady;
  final ValueChanged<EmailOutboxTask> onSend;
  final ValueChanged<EmailOutboxTask> onShowDetails;
  final ValueChanged<EmailOutboxTask> onDelete;

  @override
  Widget build(BuildContext context) {
    final actions = _actions();
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.76,
        ),
        child: Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      task.packageRole ==
                              EmailOutboxPackageRole.attachmentManifest
                          ? Icons.attach_file
                          : Icons.mail_outline,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Flexible(child: Text(_bubbleTitle)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  task.plaintextPreviewLocalOnly ??
                      (task.packageRole ==
                              EmailOutboxPackageRole.attachmentManifest
                          ? '附件'
                          : '邮件消息'),
                  textAlign: TextAlign.right,
                ),
                const SizedBox(height: 6),
                Text(
                  _bubbleStatus,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                if (task.status == EmailOutboxTaskStatus.failed) ...[
                  const SizedBox(height: 6),
                  Text(
                    _friendlyTaskError(task),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                    textAlign: TextAlign.right,
                  ),
                ],
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.end,
                    children: actions,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _actions() {
    TextButton action(String label, VoidCallback onPressed) {
      return TextButton(onPressed: onPressed, child: Text(label));
    }

    return switch (task.status) {
      EmailOutboxTaskStatus.ready => [
          action('详情', () => onShowDetails(task)),
          action('复制正文', () => onCopy(task)),
          action('SMTP 发送', () => onSend(task)),
          action('标记手动发送', () => onManualSent(task)),
          action('取消', () => onCancel(task)),
          action('删除', () => onDelete(task)),
        ],
      EmailOutboxTaskStatus.copied => [
          action('详情', () => onShowDetails(task)),
          action('再次复制', () => onCopy(task)),
          action('SMTP 发送', () => onSend(task)),
          action('标记手动发送', () => onManualSent(task)),
          action('取消', () => onCancel(task)),
        ],
      EmailOutboxTaskStatus.manualSent => [
          action('详情', () => onShowDetails(task)),
          action('复制正文', () => onCopy(task)),
        ],
      EmailOutboxTaskStatus.sending => [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Text('发送中'),
          ),
        ],
      EmailOutboxTaskStatus.sent => [
          action('详情', () => onShowDetails(task)),
          action('复制正文', () => onCopy(task)),
        ],
      EmailOutboxTaskStatus.failed => [
          action('详情', () => onShowDetails(task)),
          action('重试 SMTP', () => onSend(task)),
          action('复制正文', () => onCopy(task)),
          action('恢复待发送', () => onRestoreReady(task)),
          action('删除', () => onDelete(task)),
        ],
      EmailOutboxTaskStatus.cancelled => [
          action('恢复待发送', () => onRestoreReady(task)),
          action('删除', () => onDelete(task)),
        ],
      EmailOutboxTaskStatus.draft => [
          action('恢复待发送', () => onRestoreReady(task)),
          action('删除', () => onDelete(task)),
        ],
    };
  }

  bool get _waitingKeyPackage {
    if (task.dependencyTaskIds.isEmpty) return false;
    final byId = {for (final item in allTasks) item.id: item};
    return task.dependencyTaskIds.any(
      (id) => byId[id]?.status != EmailOutboxTaskStatus.sent,
    );
  }

  String get _bubbleTitle {
    if (task.packageRole == EmailOutboxPackageRole.attachmentManifest) {
      return '附件';
    }
    return task.isPlaceholderPackage ? '测试邮件' : '邮箱消息';
  }

  String get _bubbleStatus {
    if (_waitingKeyPackage) return '等待 keyPackage';
    return switch (task.status) {
      EmailOutboxTaskStatus.ready => '待发送',
      EmailOutboxTaskStatus.copied => '已复制，待发送',
      EmailOutboxTaskStatus.manualSent => '已手动确认发送',
      EmailOutboxTaskStatus.sending => '发送中',
      EmailOutboxTaskStatus.sent => '已发送',
      EmailOutboxTaskStatus.failed => '失败',
      EmailOutboxTaskStatus.cancelled => '已取消',
      EmailOutboxTaskStatus.draft => '草稿',
    };
  }
}

bool _isDebugOnlyTask(EmailOutboxTask task) {
  return task.packageRole == EmailOutboxPackageRole.keyPackage ||
      task.packageRole == EmailOutboxPackageRole.keyCrossCheck ||
      task.packageRole == EmailOutboxPackageRole.attachmentChunk;
}

EmailOutboxTask? _latestVisibleTask(List<EmailOutboxTask>? tasks) {
  final visible = (tasks ?? const <EmailOutboxTask>[])
      .where((task) => !_isDebugOnlyTask(task))
      .toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  return visible.isEmpty ? null : visible.first;
}

String _friendlyTaskStatus(EmailOutboxTask task) {
  if (task.dependencyTaskIds.isNotEmpty &&
      task.status != EmailOutboxTaskStatus.sent &&
      task.status != EmailOutboxTaskStatus.failed) {
    return '等待密钥包';
  }
  return switch (task.status) {
    EmailOutboxTaskStatus.ready => '待发送',
    EmailOutboxTaskStatus.copied => '已复制',
    EmailOutboxTaskStatus.manualSent => '已手动发送',
    EmailOutboxTaskStatus.sending => '发送中',
    EmailOutboxTaskStatus.sent => '已发送',
    EmailOutboxTaskStatus.failed => '发送失败',
    EmailOutboxTaskStatus.cancelled => '已取消',
    EmailOutboxTaskStatus.draft => '草稿',
  };
}

String _friendlyTaskError(EmailOutboxTask task) {
  final raw = task.error?.toLowerCase() ?? '';
  if (raw.contains('credential') ||
      raw.contains('auth') ||
      raw.contains('login')) {
    return '邮箱登录失败，请检查 Gmail 授权码';
  }
  if (raw.contains('keypackage') || raw.contains('设备公钥')) {
    return '缺少联系人设备密钥，请先扫码验证联系人';
  }
  if (raw.contains('decrypt')) return '无法解密，请确认对方密钥是否正确';
  if (raw.contains('attachment')) return '附件还没接收完整';
  return '发送失败，请重试';
}

String _shortTime(int millis) {
  if (millis <= 0) return '';
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  final now = DateTime.now();
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  if (time.year == now.year && time.month == now.month && time.day == now.day) {
    return '$hh:$mm';
  }
  return '${time.month}/${time.day} $hh:$mm';
}

class _EmailCommandInput extends StatelessWidget {
  const _EmailCommandInput({
    required this.controller,
    required this.onSubmit,
    required this.onCopyLatest,
    required this.onAttachFile,
  });

  final TextEditingController controller;
  final VoidCallback onSubmit;
  final VoidCallback onCopyLatest;
  final VoidCallback onAttachFile;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + bottom),
        child: Row(
          children: [
            IconButton(
              tooltip: '复制最近邮件包',
              icon: const Icon(Icons.copy_outlined),
              onPressed: onCopyLatest,
            ),
            IconButton(
              tooltip: '添加附件',
              icon: const Icon(Icons.attach_file),
              onPressed: onAttachFile,
            ),
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: '输入内容后生成本地加密包',
                  helperText: '使用 local-dev-only 开发密钥，不能用于真实安全通信',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: '生成本地加密包',
              icon: const Icon(Icons.send_outlined),
              onPressed: onSubmit,
            ),
          ],
        ),
      ),
    );
  }
}

enum _EmailTargetKind {
  contact,
  customRecipient,
}

class _EmailTarget {
  const _EmailTarget._({
    required this.kind,
    required this.targetId,
    required this.title,
    this.emailAddress,
  });

  factory _EmailTarget.contact({
    required String targetId,
    required String title,
    String? emailAddress,
  }) {
    return _EmailTarget._(
      kind: _EmailTargetKind.contact,
      targetId: targetId,
      title: title,
      emailAddress: emailAddress,
    );
  }

  factory _EmailTarget.customRecipient({
    required String targetId,
    required String title,
    required String emailAddress,
  }) {
    return _EmailTarget._(
      kind: _EmailTargetKind.customRecipient,
      targetId: targetId,
      title: title,
      emailAddress: emailAddress,
    );
  }

  final _EmailTargetKind kind;
  final String targetId;
  final String title;
  final String? emailAddress;

  _EmailTarget copyWith({String? emailAddress}) {
    return _EmailTarget._(
      kind: kind,
      targetId: targetId,
      title: title,
      emailAddress: emailAddress ?? this.emailAddress,
    );
  }
}

class _PreparedMailConversationKey {
  const _PreparedMailConversationKey({
    required this.record,
    required this.dependencyTaskIds,
    this.keyPackageTaskId,
  });

  final MailConversationKeyRecord record;
  final List<String> dependencyTaskIds;
  final String? keyPackageTaskId;
}

String _avatarText(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '?';
  return trimmed.characters.first.toUpperCase();
}
