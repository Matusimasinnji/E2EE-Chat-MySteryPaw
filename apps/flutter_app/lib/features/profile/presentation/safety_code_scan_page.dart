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
          content: const Text('二维码中的身份指纹与该联系人不一致。不会覆盖本地安全码。'),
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
