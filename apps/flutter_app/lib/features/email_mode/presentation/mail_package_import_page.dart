import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../data/mail_package_codec.dart';
import '../data/mail_package_import_store.dart';

class MailPackageImportPage extends ConsumerStatefulWidget {
  const MailPackageImportPage({super.key});

  @override
  ConsumerState<MailPackageImportPage> createState() =>
      _MailPackageImportPageState();
}

class _MailPackageImportPageState extends ConsumerState<MailPackageImportPage> {
  final _controller = TextEditingController();
  String? _result;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _parse() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    setState(() {
      _result = null;
      _error = null;
      _busy = true;
    });
    try {
      final codec = MailPackageCodec();
      final store = MailPackageImportStore();
      final envelope = codec.parseMailBody(_controller.text);
      final importedIds = await store.importedPackageIds(userId);
      codec.validateEnvelope(envelope, importedPackageIds: importedIds);
      final decision = await store.inspectOuterPackage(
        userId: userId,
        packageId: envelope.packageId,
      );
      if (decision.status == MailPackageImportStatus.duplicatePackage) {
        throw FormatException(decision.message ?? '该加密包已经导入过');
      }
      await store.writeRecord(
        userId,
        MailPackageImportRecord(
          packageId: envelope.packageId,
          canonicalHash: envelope.integrity.canonicalHash,
          routingHint: envelope.routingHint,
          keyHint: envelope.keyHint,
          importedAt: DateTime.now().millisecondsSinceEpoch,
          status: MailPackageImportStatus.pendingVerification,
          note: '外层格式校验通过，仅记录待验证状态；尚未解密写入聊天。',
        ),
      );
      setState(() {
        _result = '外层格式校验通过，已记录待验证包。\n'
            '当前仅校验外层格式，尚未解密写入聊天。\n'
            'packageId: ${envelope.packageId}\n'
            'createdAtBucket: ${envelope.createdAtBucket}\n'
            '状态：等待内层解密和会话绑定';
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = '加密包格式错误');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('导入邮箱加密包')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            elevation: 0,
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('当前阶段只做外层校验'),
              subtitle: Text('导入后会进入待验证状态，尚未解密写入聊天。'),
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
            label: const Text('校验并记录加密包'),
          ),
          if (_result != null) ...[
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(_result!),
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
