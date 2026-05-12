import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_base_url_controller.dart';

Future<void> showApiBaseUrlDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final controller = TextEditingController(
    text: ref.read(apiBaseUrlControllerProvider),
  );
  final next = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('后端 API 设置'),
      content: TextField(
        controller: controller,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          labelText: 'API 地址',
          helperText: '例如 https://example.workers.dev',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop('__reset__'),
          child: const Text('恢复默认'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text),
          child: const Text('保存'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (next == null || !context.mounted) return;

  try {
    if (next == '__reset__') {
      await ref.read(apiBaseUrlControllerProvider.notifier).reset();
    } else {
      await ref.read(apiBaseUrlControllerProvider.notifier).setBaseUrl(next);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('API 地址已更新，后续请求将使用新地址')),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString())),
    );
  }
}
