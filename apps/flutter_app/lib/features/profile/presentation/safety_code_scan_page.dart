import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/auth/session_controller.dart';
import '../../../security/safety_code.dart';
import '../../../security/safety_code_qr.dart';
import '../../../security/safety_verification_store.dart';
import '../../contacts/data/contact_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../conversations/data/conversation_repository.dart';
import '../../email_mode/data/email_account_models.dart';
import '../../email_mode/data/contact_device_key_store.dart';
import '../../email_mode/data/email_mode_repository.dart';
import '../../keys/data/device_key_repository.dart';

class SafetyCodeScanPage extends ConsumerStatefulWidget {
  const SafetyCodeScanPage({super.key});

  @override
  ConsumerState<SafetyCodeScanPage> createState() => _SafetyCodeScanPageState();
}

class _SafetyCodeScanPageState extends ConsumerState<SafetyCodeScanPage> {
  MobileScannerController? _controller;
  bool _handled = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _handleQr(String raw) async {
    late SafetyCodeQrProfile profile;
    try {
      profile = SafetyCodeQrProfile.parse(raw);
    } catch (_) {
      setState(() => _message = '无法识别该安全码二维码');
      return;
    }

    final myUserId = ref.read(sessionControllerProvider).user?.id;
    if (myUserId == null) return;
    final contacts = await ref.read(contactRepositoryProvider).list(myUserId);
    ContactEntry? contact;
    for (final item in contacts) {
      if (item.id == profile.contactId) {
        contact = item;
        break;
      }
    }
    if (contact == null) {
      setState(() => _message = '本地没有匹配的联系人，请先添加联系人');
      return;
    }
    final verifiedContact = contact;

    final myRecord = await ref.read(identityKeyRecordProvider.future);
    final peerDevice = await _loadPeerDevice(verifiedContact.id);
    if (myRecord == null || peerDevice == null) {
      setState(() => _message = '缺少可校验的身份密钥');
      return;
    }
    if (!profile.hasExpectedFingerprint(peerDevice.publicFingerprint)) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('高风险：安全码不一致'),
          content: const Text('二维码中的身份指纹与该联系人不一致。不会覆盖本地安全码或邮箱资料。'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      setState(() => _message = '安全码不一致');
      return;
    }

    final safetyCode = SafetyCode.generate(
      myUserId: myUserId,
      peerUserId: verifiedContact.id,
      myIdentityPublicKey: myRecord.identityPublicKey,
      peerIdentityPublicKey: peerDevice.identityPublicKey,
    );
    await SafetyVerificationStore().write(
      myUserId: myUserId,
      record: SafetyVerificationRecord(
        peerUserId: verifiedContact.id,
        peerKeyId: peerDevice.keyId,
        peerFingerprint: peerDevice.publicFingerprint,
        safetyCodeHash: safetyCode.rawHashHex,
        verifiedAt: DateTime.now(),
      ),
    );
    await ContactDeviceKeyStore().upsert(
      ContactDeviceKeyRecord(
        userId: myUserId,
        contactId: verifiedContact.id,
        peerUserId: verifiedContact.id,
        device: peerDevice,
        importedAt: DateTime.now().millisecondsSinceEpoch,
        source: 'safetyCode',
        verifiedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    if (profile.emails.isNotEmpty && mounted) {
      await _confirmImportEmails(myUserId, verifiedContact.id, profile.emails);
    }
    if (!mounted) return;
    setState(() => _message = '${verifiedContact.title} 的安全码已验证');
  }

  Future<DevicePublicKeys?> _loadPeerDevice(String contactId) async {
    final devices = await ref
        .read(conversationRepositoryProvider)
        .listPublicDeviceKeysForUser(contactId);
    for (final device in devices) {
      if (device.isActive && device.identityPublicKey.trim().isNotEmpty) {
        return device;
      }
    }
    return null;
  }

  Future<void> _confirmImportEmails(
    String myUserId,
    String contactId,
    List<SafetyCodeQrEmail> emails,
  ) async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('导入邮箱资料'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Text('指纹已匹配。确认后导入二维码中的邮箱声明。'),
                  const SizedBox(height: 12),
                  for (final email in emails)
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
    final now = DateTime.now();
    await ref.read(emailModeRepositoryProvider).importContactEmails(
          myUserId,
          contactId,
          emails
              .map(
                (email) => ContactEmailAddress(
                  id: _newId('qrmail'),
                  contactId: contactId,
                  email: email.email.trim().toLowerCase(),
                  remark: email.remark,
                  canReceiveFromThisAddress: email.canReceiveFromThisAddress,
                  canSendToThisAddress: email.canSendToThisAddress,
                  isDefaultSendTarget: false,
                  isDefaultReceiveIdentity: false,
                  verified: true,
                  verificationSource: ContactEmailVerificationSource.qrcode,
                  createdAt: now,
                  updatedAt: now,
                ),
              )
              .toList(growable: false),
        );
    ref.invalidate(contactEmailAddressesProvider(contactId));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final controller = _controller;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('扫描安全码')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_message != null)
            Card(
              elevation: 0,
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(_message!),
              ),
            ),
          const SizedBox(height: 12),
          SizedBox(
            height: min(MediaQuery.sizeOf(context).height * 0.64, 560),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: controller == null
                  ? const Center(child: CircularProgressIndicator())
                  : MobileScanner(
                      controller: controller,
                      onDetect: (capture) async {
                        if (_handled) return;
                        for (final barcode in capture.barcodes) {
                          final raw = barcode.rawValue?.trim();
                          if (raw == null || raw.isEmpty) continue;
                          _handled = true;
                          await controller.stop();
                          await _handleQr(raw);
                          await controller.start();
                          _handled = false;
                          break;
                        }
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

String _newId(String prefix) {
  final random = Random.secure().nextInt(1 << 32).toRadixString(16);
  return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$random';
}
