import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_base_url_controller.dart';
import '../core/auth/session_controller.dart';
import '../core/network/dio_factory.dart';
import '../features/conversations/data/conversation_cache_repository.dart';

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
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Changing API servers clears the session. A malicious server can affect login and device key upload flows.',
          ),
          TextField(
            controller: controller,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'API URL',
              helperText: 'Example: https://example.workers.dev',
            ),
          ),
        ],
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
    final userId = ref.read(sessionControllerProvider).user?.id;
    await ref.read(sessionCookieStoreProvider).clear();
    if (userId != null) {
      await ref.read(conversationCacheRepositoryProvider).clearAll(userId);
    }
    await ref.read(sessionControllerProvider.notifier).clear();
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
