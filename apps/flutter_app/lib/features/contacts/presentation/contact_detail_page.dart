import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../security/identity_key_manager.dart';
import '../../../security/safety_code.dart';
import '../../../security/safety_code_qr.dart';
import '../../../security/safety_verification_store.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../conversations/data/conversation_repository.dart';
import '../../email_mode/data/email_account_models.dart';
import '../../email_mode/data/contact_email_profile_sync.dart';
import '../../email_mode/data/contact_device_key_store.dart';
import '../../email_mode/data/email_mode_repository.dart';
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
                        _ContactEmailSection(contact: contact),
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
    final emails = await ref
        .read(emailModeRepositoryProvider)
        .listContactEmails(widget.info.myUserId, widget.contact.id);
    return SafetyCodeQrProfile.create(
      contactId: widget.contact.id,
      identityFingerprint: widget.info.peerDevice.publicFingerprint,
      deviceFingerprint: widget.info.peerDevice.deviceId,
      emails: emails,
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
    await ContactDeviceKeyStore().upsert(
      ContactDeviceKeyRecord(
        userId: widget.info.myUserId,
        contactId: widget.contact.id,
        peerUserId: widget.contact.id,
        device: widget.info.peerDevice,
        importedAt: DateTime.now().millisecondsSinceEpoch,
        source: 'safetyCode',
        verifiedAt: DateTime.now().millisecondsSinceEpoch,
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
    if (profile.emails.isNotEmpty && mounted) {
      await _confirmImportEmails(profile);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('安全码已验证')),
    );
  }

  Future<void> _confirmImportEmails(SafetyCodeQrProfile profile) async {
    final incoming = profile.emails
        .map(
          (email) => ContactEmailAddress(
            id: _newId('qrmail'),
            contactId: widget.contact.id,
            email: email.email.trim().toLowerCase(),
            remark: email.remark,
            canReceiveFromThisAddress: email.canReceiveFromThisAddress,
            canSendToThisAddress: email.canSendToThisAddress,
            isDefaultSendTarget: false,
            isDefaultReceiveIdentity: false,
            verified: true,
            verificationSource: ContactEmailVerificationSource.qrcode,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        )
        .toList(growable: false);
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('导入邮箱资料'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Text('确认后会写入该联系人的本地邮箱资料，不会上传服务器。'),
                  const SizedBox(height: 12),
                  for (final email in incoming)
                    ListTile(
                      dense: true,
                      title: Text(email.email),
                      subtitle: Text(email.remark.isEmpty
                          ? '扫码添加'
                          : '扫码添加 · ${email.remark}'),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('导入'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await ref.read(emailModeRepositoryProvider).importContactEmails(
          widget.info.myUserId,
          widget.contact.id,
          incoming,
        );
    ref.invalidate(contactEmailAddressesProvider(widget.contact.id));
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

class _ContactEmailSection extends ConsumerWidget {
  const _ContactEmailSection({required this.contact});

  final ContactEntry contact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    final emails = ref.watch(contactEmailAddressesProvider(contact.id));
    return _PlainCard(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.alternate_email_outlined),
            title: const Text('邮箱资料'),
            subtitle: emails.when(
              data: (items) {
                final active = items.where((item) => !item.disabled).length;
                return Text(active == 0 ? '未添加联系人邮箱' : '$active 个已启用邮箱');
              },
              loading: () => const Text('正在加载'),
              error: (_, __) => const Text('加载失败'),
            ),
            trailing: IconButton(
              tooltip: '添加邮箱',
              icon: const Icon(Icons.add),
              onPressed: userId == null
                  ? null
                  : () => _editEmail(context, ref, userId, contact),
            ),
          ),
          emails.when(
            data: (items) {
              if (items.isEmpty) {
                return Column(
                  children: [
                    const ListTile(
                      title: Text('暂无邮箱'),
                      subtitle: Text('可手动添加、扫码导入或通过来信发现后确认添加'),
                    ),
                    _ContactEmailActions(
                      contact: contact,
                      emails: items,
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  for (final email in items)
                    _ContactEmailTile(
                      email: email,
                      onEdit: userId == null
                          ? null
                          : () => _editEmail(context, ref, userId, contact,
                              existing: email),
                      onDelete: userId == null
                          ? null
                          : () async {
                              await ref
                                  .read(emailModeRepositoryProvider)
                                  .markContactEmailDisabled(
                                    userId,
                                    contact.id,
                                    email.id,
                                  );
                              ref.invalidate(
                                  contactEmailAddressesProvider(contact.id));
                            },
                    ),
                  _ContactEmailActions(
                    contact: contact,
                    emails: items,
                  ),
                ],
              );
            },
            loading: () => const Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            error: (error, _) => ListTile(title: Text(error.toString())),
          ),
        ],
      ),
    );
  }

  Future<void> _editEmail(
    BuildContext context,
    WidgetRef ref,
    String userId,
    ContactEntry contact, {
    ContactEmailAddress? existing,
  }) async {
    final result = await showModalBottomSheet<ContactEmailAddress>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _ContactEmailEditSheet(
        contactId: contact.id,
        initial: existing,
      ),
    );
    if (result == null) return;
    await ref.read(emailModeRepositoryProvider).upsertContactEmail(
          userId,
          result,
        );
    ref.invalidate(contactEmailAddressesProvider(contact.id));
  }
}

class _ContactEmailTile extends StatelessWidget {
  const _ContactEmailTile({
    required this.email,
    required this.onEdit,
    required this.onDelete,
  });

  final ContactEmailAddress email;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final muted = email.disabled;
    return ListTile(
      enabled: !muted,
      leading: Icon(email.verified
          ? Icons.verified_outlined
          : Icons.report_gmailerrorred_outlined),
      title: Text(email.email),
      subtitle: Text(
        [
          if (email.remark.isNotEmpty) email.remark,
          if (email.canReceiveFromThisAddress) '可识别来信',
          if (email.canSendToThisAddress) '可发送',
          if (email.isDefaultSendTarget) '默认发信',
          if (email.disabled) '已停用',
          email.verificationSource.label,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Wrap(
        spacing: 4,
        children: [
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: '停用',
            icon: const Icon(Icons.delete_outline),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _ContactEmailActions extends ConsumerWidget {
  const _ContactEmailActions({
    required this.contact,
    required this.emails,
  });

  final ContactEntry contact;
  final List<ContactEmailAddress> emails;

  Future<DevicePublicKeys?> _loadPeerDevice(WidgetRef ref) async {
    final devices = await ref
        .read(conversationRepositoryProvider)
        .listPublicDeviceKeysForUser(contact.id);
    for (final device in devices) {
      if (device.isActive && device.identityPublicKey.trim().isNotEmpty) {
        return device;
      }
    }
    return null;
  }

  Future<void> _exportQr(BuildContext context, WidgetRef ref) async {
    try {
      final peerDevice = await _loadPeerDevice(ref);
      if (peerDevice == null) {
        throw const AppError('缺少可校验的联系人身份密钥。');
      }
      final profile = await SafetyCodeQrProfile.create(
        contactId: contact.id,
        identityFingerprint: peerDevice.publicFingerprint,
        deviceFingerprint: peerDevice.deviceId,
        emails: emails,
        sign: (payload) =>
            ref.read(identityKeyManagerProvider).signIdentityPayload(payload),
      );
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('导出二维码资料'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              QrImageView(
                data: profile.encode(),
                version: QrVersions.auto,
                size: 240,
                backgroundColor: Colors.white,
              ),
              const SizedBox(height: 12),
              const Text('二维码只包含公开指纹、邮箱声明、时间和签名，不包含私钥或会话密钥。'),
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
    } on AppError catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _copySyncMessage(BuildContext context, WidgetRef ref) async {
    final peerDevice = await _loadPeerDevice(ref);
    if (peerDevice == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('缺少可校验的联系人身份密钥')),
      );
      return;
    }
    final draft = ContactEmailProfileUpdate(
      contactId: contact.id,
      identityFingerprint: peerDevice.publicFingerprint,
      emails: emails.where((email) => !email.disabled).toList(growable: false),
      operation: ContactEmailProfileOperation.upsert,
      createdAt: DateTime.now(),
      signature: '',
    );
    final canonical = canonicalJson(draft.toJson(includeSignature: false));
    final signature = await ref
        .read(identityKeyManagerProvider)
        .signIdentityPayload(canonical);
    final signed = ContactEmailProfileUpdate(
      contactId: draft.contactId,
      identityFingerprint: draft.identityFingerprint,
      emails: draft.emails,
      operation: draft.operation,
      createdAt: draft.createdAt,
      signature: signature,
    );
    await Clipboard.setData(
      ClipboardData(text: signed.encodeForEncryptedMessage()),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('邮箱资料同步消息已生成，可通过 E2EE 消息发送')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.sync_outlined),
          title: const Text('同步给对方'),
          subtitle: const Text('生成联系人邮箱资料同步消息，发送前仍需走 E2EE 通道'),
          onTap: () => _copySyncMessage(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.qr_code_2_outlined),
          title: const Text('导出二维码资料'),
          subtitle: const Text('可让对方扫码导入这些邮箱声明'),
          onTap: () => _exportQr(context, ref),
        ),
      ],
    );
  }
}

class _ContactEmailEditSheet extends StatefulWidget {
  const _ContactEmailEditSheet({
    required this.contactId,
    this.initial,
  });

  final String contactId;
  final ContactEmailAddress? initial;

  @override
  State<_ContactEmailEditSheet> createState() => _ContactEmailEditSheetState();
}

class _ContactEmailEditSheetState extends State<_ContactEmailEditSheet> {
  late final TextEditingController _emailController =
      TextEditingController(text: widget.initial?.email ?? '');
  late final TextEditingController _remarkController =
      TextEditingController(text: widget.initial?.remark ?? '');
  late bool _canReceive = widget.initial?.canReceiveFromThisAddress ?? true;
  late bool _canSend = widget.initial?.canSendToThisAddress ?? true;
  late bool _defaultSend = widget.initial?.isDefaultSendTarget ?? false;
  late bool _defaultReceive = widget.initial?.isDefaultReceiveIdentity ?? false;
  late bool _verified = widget.initial?.verified ?? false;

  @override
  void dispose() {
    _emailController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '邮箱地址'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _remarkController,
              decoration: const InputDecoration(labelText: '备注'),
            ),
            SwitchListTile(
              value: _canReceive,
              title: const Text('可接收来自此邮箱'),
              onChanged: (value) => setState(() => _canReceive = value),
            ),
            SwitchListTile(
              value: _canSend,
              title: const Text('可发送到此邮箱'),
              onChanged: (value) => setState(() => _canSend = value),
            ),
            SwitchListTile(
              value: _defaultSend,
              title: const Text('默认发送目标'),
              onChanged: _canSend
                  ? (value) => setState(() => _defaultSend = value)
                  : null,
            ),
            SwitchListTile(
              value: _defaultReceive,
              title: const Text('默认来信识别邮箱'),
              onChanged: _canReceive
                  ? (value) => setState(() => _defaultReceive = value)
                  : null,
            ),
            SwitchListTile(
              value: _verified,
              title: const Text('标记为已验证邮箱'),
              subtitle: const Text('安全码未验证时请谨慎使用'),
              onChanged: (value) => setState(() => _verified = value),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                final email = _emailController.text.trim().toLowerCase();
                if (!email.contains('@') || !email.contains('.')) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('请输入有效邮箱地址')),
                  );
                  return;
                }
                final now = DateTime.now();
                Navigator.of(context).pop(
                  ContactEmailAddress(
                    id: widget.initial?.id ?? _newId('mail'),
                    contactId: widget.contactId,
                    email: email,
                    remark: _remarkController.text.trim(),
                    canReceiveFromThisAddress: _canReceive,
                    canSendToThisAddress: _canSend,
                    isDefaultSendTarget: _canSend && _defaultSend,
                    isDefaultReceiveIdentity: _canReceive && _defaultReceive,
                    verified: _verified,
                    verificationSource: widget.initial?.verificationSource ??
                        ContactEmailVerificationSource.manual,
                    createdAt: widget.initial?.createdAt ?? now,
                    updatedAt: now,
                    disabled: false,
                  ),
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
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

String _newId(String prefix) {
  final random = Random.secure().nextInt(1 << 32).toRadixString(16);
  return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$random';
}
