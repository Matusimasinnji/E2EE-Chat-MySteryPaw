import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/auth/session_controller.dart';
import '../../../security/identity_key_manager.dart';
import '../../../security/safety_code.dart';
import '../../../security/safety_code_qr.dart';
import '../../../security/safety_verification_store.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../conversations/data/conversation_repository.dart';
import '../../keys/data/device_key_repository.dart';
import '../data/contact_repository.dart';

class ContactDetailPage extends ConsumerWidget {
  const ContactDetailPage({required this.contactId, super.key});

  final String contactId;

  Future<ContactEntry?> _load(WidgetRef ref) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return null;
    return ref.read(contactRepositoryProvider).findById(userId, contactId);
  }

  Future<void> _editRemark(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final controller = TextEditingController(text: contact.remark ?? '');
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('编辑备注'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '备注'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null) return;
    await ref.read(contactRepositoryProvider).updateRemark(
          userId,
          contact.id,
          next,
        );
    if (contact.conversationId != null) {
      await ref.read(conversationLocalSettingsProvider).writeRemark(
            userId,
            contact.conversationId!,
            next,
          );
    }
    ref.invalidate(contactsProvider);
  }

  Future<void> _sendMessage(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    if (contact.conversationId != null) {
      context.push('/chats/${contact.conversationId}');
      return;
    }
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final conversation = await ref
        .read(conversationRepositoryProvider)
        .createOneToOneConversation(
          UserSearchResult(
            id: contact.id,
            email: contact.effectiveEmail ?? contact.email,
            displayName: contact.title,
            contactCode: contact.effectiveContactCode,
            isGuest: contact.isGuest,
          ),
        );
    await ref
        .read(contactRepositoryProvider)
        .attachConversation(userId, contact.id, conversation.id);
    ref.invalidate(contactsProvider);
    if (context.mounted) {
      context.push('/chats/${conversation.id}');
    }
  }

  Future<void> _showContactQr(
    BuildContext context,
    ContactEntry contact,
  ) {
    final kind = contact.qrContactKind;
    final value = contact.qrContactValue;
    if (kind == null || value == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前联系人暂无可分享的联络码或邮箱')),
      );
      return Future.value();
    }
    final payload = {
      'kind': 'e2ee-contact-v1',
      'type': kind,
      'value': value,
    };
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${contact.title} 的联络二维码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: jsonEncode(payload),
              version: QrVersions.auto,
              size: 240,
              backgroundColor: Colors.white,
            ),
            const SizedBox(height: 12),
            SelectableText(kind == 'contactCode' ? '联络码：$value' : value),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref.read(contactRepositoryProvider).remove(userId, contact.id);
    ref.invalidate(contactsProvider);
    if (context.mounted) context.pop();
  }

  Future<void> _toggleBlock(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
    bool blocked,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(contactRepositoryProvider)
        .setBlocked(userId, contact.id, blocked);
    ref.invalidate(contactsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(blocked ? '已拉黑 ${contact.title}' : '已取消拉黑')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<ContactEntry?>(
      future: _load(ref),
      builder: (context, snapshot) {
        final contact = snapshot.data;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Scaffold(
          backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
          appBar: AppBar(title: Text(contact?.title ?? '联系人详情')),
          body: snapshot.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : contact == null
                  ? const Center(child: Text('联系人不存在'))
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        _ProfileCard(contact: contact),
                        const SizedBox(height: 12),
                        _ActionCard(
                          contact: contact,
                          onSendMessage: () =>
                              _sendMessage(context, ref, contact),
                          onShowQr: () => _showContactQr(context, contact),
                          onEditRemark: () =>
                              _editRemark(context, ref, contact),
                          onDelete: () => _delete(context, ref, contact),
                        ),
                        const SizedBox(height: 12),
                        _SafetyCodeSection(contact: contact),
                        const SizedBox(height: 12),
                        _BlockCard(
                          contact: contact,
                          onToggle: () => _toggleBlock(
                            context,
                            ref,
                            contact,
                            !contact.blocked,
                          ),
                        ),
                      ],
                    ),
        );
      },
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.contact});

  final ContactEntry contact;

  @override
  Widget build(BuildContext context) {
    return _PlainCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            CircleAvatar(
              radius: 32,
              child: Text(contact.title.isEmpty ? '?' : contact.title[0]),
            ),
            const SizedBox(height: 12),
            Text(contact.title, style: Theme.of(context).textTheme.titleLarge),
            if (contact.effectiveEmail != null) ...[
              const SizedBox(height: 4),
              Text(contact.effectiveEmail!),
            ],
            if (contact.effectiveContactCode != null) ...[
              const SizedBox(height: 4),
              SelectableText('联络码：${contact.effectiveContactCode}'),
            ],
            if (contact.effectiveEmail == null &&
                contact.effectiveContactCode == null) ...[
              const SizedBox(height: 4),
              const Text('已从聊天保存，暂无联络码'),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.contact,
    required this.onSendMessage,
    required this.onShowQr,
    required this.onEditRemark,
    required this.onDelete,
  });

  final ContactEntry contact;
  final VoidCallback onSendMessage;
  final VoidCallback onShowQr;
  final VoidCallback onEditRemark;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return _PlainCard(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.chat_outlined),
            title: const Text('发送信息'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onSendMessage,
          ),
          ListTile(
            leading: const Icon(Icons.qr_code_2_outlined),
            title: const Text('联络二维码'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onShowQr,
          ),
          ListTile(
            leading: const Icon(Icons.edit_note_outlined),
            title: const Text('编辑本地备注'),
            subtitle: Text(contact.remark ?? '未设置'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onEditRemark,
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('删除联系人'),
            onTap: onDelete,
          ),
        ],
      ),
    );
  }
}

class _SafetyCodeSection extends ConsumerWidget {
  const _SafetyCodeSection({required this.contact});

  final ContactEntry contact;

  Future<_SafetyContext?> _loadSafety(WidgetRef ref) async {
    final myUserId = ref.read(sessionControllerProvider).user?.id;
    if (myUserId == null) return null;
    final myRecord = await ref.read(identityKeyRecordProvider.future);
    final devices = await ref
        .read(conversationRepositoryProvider)
        .listPublicDeviceKeysForUser(contact.id);
    DevicePublicKeys? peerDevice;
    for (final device in devices) {
      if (device.isActive && device.identityPublicKey.trim().isNotEmpty) {
        peerDevice = device;
        break;
      }
    }
    if (myRecord == null || peerDevice == null) return null;
    final safetyCode = SafetyCode.generate(
      myUserId: myUserId,
      peerUserId: contact.id,
      myIdentityPublicKey: myRecord.identityPublicKey,
      peerIdentityPublicKey: peerDevice.identityPublicKey,
    );
    final store = SafetyVerificationStore();
    final record = await store.read(myUserId: myUserId, peerUserId: contact.id);
    final status = await store.isStillVerified(
      myUserId: myUserId,
      peerUserId: contact.id,
      peerKeyId: peerDevice.keyId,
      peerFingerprint: peerDevice.publicFingerprint,
      safetyCodeHash: safetyCode.rawHashHex,
    );
    return _SafetyContext(
      myUserId: myUserId,
      myRecord: myRecord,
      peerDevice: peerDevice,
      safetyCode: safetyCode,
      status: status,
      verifiedAt: record?.verifiedAt,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<_SafetyContext?>(
      future: _loadSafety(ref),
      builder: (context, snapshot) {
        final info = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done) {
          return const _PlainCard(
            child: ListTile(
              leading: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              title: Text('安全码'),
              subtitle: Text('正在加载可验证身份密钥'),
            ),
          );
        }
        if (info == null) {
          return const _PlainCard(
            child: ListTile(
              leading: Icon(Icons.verified_user_outlined),
              title: Text('安全码'),
              subtitle: Text('缺少可校验的身份密钥'),
            ),
          );
        }
        return _PlainCard(
          child: Column(
            children: [
              ListTile(
                leading: Icon(_statusIcon(info.status)),
                title: const Text('安全码'),
                subtitle: Text(_statusSubtitle(info)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _ContactSafetyCodePage(
                      contact: contact,
                      info: info,
                    ),
                  ),
                ),
              ),
              if (info.status == SafetyVerificationStatus.changed)
                ListTile(
                  leading: Icon(
                    Icons.warning_amber_outlined,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: const Text('密钥变化提醒'),
                  subtitle: const Text('该联系人的安全码已变化，重新验证前请暂停信任新增邮箱。'),
                ),
            ],
          ),
        );
      },
    );
  }

  static IconData _statusIcon(SafetyVerificationStatus status) {
    return switch (status) {
      SafetyVerificationStatus.verified => Icons.verified_user_outlined,
      SafetyVerificationStatus.changed => Icons.warning_amber_outlined,
      SafetyVerificationStatus.missing => Icons.info_outline,
    };
  }

  static String _statusSubtitle(_SafetyContext info) {
    final prefix = switch (info.status) {
      SafetyVerificationStatus.verified => '已验证',
      SafetyVerificationStatus.changed => '已变化，需要重新验证',
      SafetyVerificationStatus.missing => '未验证',
    };
    final verifiedAt = info.verifiedAt;
    if (verifiedAt == null ||
        info.status != SafetyVerificationStatus.verified) {
      return '$prefix · ${info.safetyCode.shortFingerprint}';
    }
    return '$prefix · 上次验证 ${_formatTime(verifiedAt)}';
  }
}

class _ContactSafetyCodePage extends ConsumerStatefulWidget {
  const _ContactSafetyCodePage({
    required this.contact,
    required this.info,
  });

  final ContactEntry contact;
  final _SafetyContext info;

  @override
  ConsumerState<_ContactSafetyCodePage> createState() =>
      _ContactSafetyCodePageState();
}

class _ContactSafetyCodePageState
    extends ConsumerState<_ContactSafetyCodePage> {
  SafetyVerificationStatus get _status => widget.info.status;
  bool _busy = false;

  Future<void> _copySafetyCode() async {
    await Clipboard.setData(
      ClipboardData(text: widget.info.safetyCode.displayCode),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('安全码已复制')),
    );
  }

  Future<SafetyCodeQrProfile> _buildQrProfile() async {
    return SafetyCodeQrProfile.create(
      contactId: widget.info.myUserId,
      identityFingerprint: widget.info.myRecord.fingerprint,
      deviceFingerprint:
          widget.info.myRecord.serverDeviceId ?? widget.info.myRecord.keyId,
      sign: (payload) =>
          ref.read(identityKeyManagerProvider).signIdentityPayload(payload),
    );
  }

  Future<void> _markVerified() async {
    await SafetyVerificationStore().write(
      myUserId: widget.info.myUserId,
      record: SafetyVerificationRecord(
        peerUserId: widget.contact.id,
        peerKeyId: widget.info.peerDevice.keyId,
        peerFingerprint: widget.info.peerDevice.publicFingerprint,
        safetyCodeHash: widget.info.safetyCode.rawHashHex,
        verifiedAt: DateTime.now(),
      ),
    );
  }

  Future<void> _scanAndVerify() async {
    final raw = await _scanQrCode(context);
    if (raw == null || !mounted) return;
    late SafetyCodeQrProfile profile;
    try {
      profile = SafetyCodeQrProfile.parse(raw);
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法识别该安全码二维码')),
      );
      return;
    }

    if (!profile
        .hasExpectedFingerprint(widget.info.peerDevice.publicFingerprint)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('高风险：安全码不一致'),
          content: const Text('二维码中的身份指纹与当前联系人不一致。不会覆盖本地安全码或邮箱资料。'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }

    setState(() => _busy = true);
    await _markVerified();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('安全码已验证')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('安全码')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _PlainCard(
            child: ListTile(
              leading: Icon(_SafetyCodeSection._statusIcon(_status)),
              title: Text(_statusTitle(_status)),
              subtitle: Text('联系人：${widget.contact.title}'),
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<SafetyCodeQrProfile>(
            future: _buildQrProfile(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const _PlainCard(
                  child: ListTile(
                    leading: Icon(Icons.qr_code_2_outlined),
                    title: Text('安全码二维码'),
                    subtitle: Text('当前设备无法生成可分享二维码，请直接核对下方安全码。'),
                  ),
                );
              }
              final data = snapshot.data?.encode() ?? '';
              return _PlainCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      if (data.isEmpty)
                        const SizedBox.square(
                          dimension: 48,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        QrImageView(
                          data: data,
                          version: QrVersions.auto,
                          size: 220,
                          backgroundColor: Colors.white,
                        ),
                      const SizedBox(height: 16),
                      SelectableText(
                        widget.info.safetyCode.displayCode,
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          _PlainCard(
            child: Column(
              children: [
                ListTile(
                  title: const Text('我的指纹'),
                  subtitle: SelectableText(widget.info.myRecord.fingerprint),
                ),
                ListTile(
                  title: const Text('对方指纹'),
                  subtitle:
                      SelectableText(widget.info.peerDevice.publicFingerprint),
                ),
                ListTile(
                  title: const Text('短指纹'),
                  subtitle:
                      SelectableText(widget.info.safetyCode.shortFingerprint),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    final messenger = ScaffoldMessenger.of(context);
                    setState(() => _busy = true);
                    await _markVerified();
                    if (!mounted) return;
                    setState(() => _busy = false);
                    messenger.showSnackBar(
                      const SnackBar(content: Text('已标记为验证')),
                    );
                  },
            icon: const Icon(Icons.verified_outlined),
            label: const Text('标记为已验证'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _copySafetyCode,
            icon: const Icon(Icons.copy_outlined),
            label: const Text('复制安全码'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _scanAndVerify,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('扫描对方安全码'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await SafetyVerificationStore().delete(
                      myUserId: widget.info.myUserId,
                      peerUserId: widget.contact.id,
                    );
                    if (!mounted) return;
                    messenger.showSnackBar(
                      const SnackBar(content: Text('已清除验证状态')),
                    );
                  },
            icon: const Icon(Icons.delete_outline),
            label: const Text('清除验证状态'),
          ),
        ],
      ),
    );
  }

  static String _statusTitle(SafetyVerificationStatus status) {
    return switch (status) {
      SafetyVerificationStatus.verified => '已验证',
      SafetyVerificationStatus.changed => '安全码已更改，需要重新验证',
      SafetyVerificationStatus.missing => '未验证',
    };
  }
}

class _BlockCard extends StatelessWidget {
  const _BlockCard({
    required this.contact,
    required this.onToggle,
  });

  final ContactEntry contact;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return _PlainCard(
      child: ListTile(
        leading: Icon(
          contact.blocked ? Icons.check_circle_outline : Icons.block_outlined,
        ),
        title: Text(contact.blocked ? '取消黑名单' : '加入黑名单'),
        subtitle: Text(contact.blocked ? '移出黑名单后可正常聊天' : '加入后将阻止此联系人给你发送消息'),
        onTap: onToggle,
      ),
    );
  }
}

class _PlainCard extends StatelessWidget {
  const _PlainCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      elevation: 0,
      color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide.none,
      ),
      child: child,
    );
  }
}

class _SafetyContext {
  const _SafetyContext({
    required this.myUserId,
    required this.myRecord,
    required this.peerDevice,
    required this.safetyCode,
    required this.status,
    required this.verifiedAt,
  });

  final String myUserId;
  final IdentityKeyRecord myRecord;
  final DevicePublicKeys peerDevice;
  final SafetyCode safetyCode;
  final SafetyVerificationStatus status;
  final DateTime? verifiedAt;
}

Future<String?> _scanQrCode(BuildContext context) async {
  final controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  var handled = false;
  try {
    return await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: min(MediaQuery.sizeOf(context).height * 0.72, 560),
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.qr_code_scanner),
                title: Text('扫描安全码二维码'),
                subtitle: Text('请确认二维码来自当前联系人本人'),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: MobileScanner(
                    controller: controller,
                    onDetect: (capture) async {
                      if (handled) return;
                      for (final barcode in capture.barcodes) {
                        final raw = barcode.rawValue?.trim();
                        if (raw != null && raw.isNotEmpty) {
                          handled = true;
                          await controller.stop();
                          if (context.mounted) {
                            Navigator.of(context).pop(raw);
                          }
                          break;
                        }
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  } finally {
    await controller.dispose();
  }
}

String _formatTime(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}
