import 'package:flutter/material.dart';

import '../data/mail_package_codec.dart';

class MailPackageImportPage extends StatefulWidget {
  const MailPackageImportPage({super.key});

  @override
  State<MailPackageImportPage> createState() => _MailPackageImportPageState();
}

class _MailPackageImportPageState extends State<MailPackageImportPage> {
  final _controller = TextEditingController();
  String? _result;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _parse() {
    setState(() {
      _result = null;
      _error = null;
    });
    try {
      final codec = MailPackageCodec();
      final envelope = codec.parseMailBody(_controller.text);
      codec.validateEnvelope(envelope);
      setState(() {
        _result =
            '格式校验通过\npackageId: ${envelope.packageId}\ncreatedAtBucket: ${envelope.createdAtBucket}';
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = '加密包格式错误');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('导入邮箱加密包')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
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
            onPressed: _parse,
            icon: const Icon(Icons.verified_outlined),
            label: const Text('校验加密包'),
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
