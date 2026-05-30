import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../conversations/data/conversation_repository.dart';
import '../data/email_account_models.dart';
import '../data/email_mode_repository.dart';

class EmailModeChatCardsPage extends ConsumerWidget {
  const EmailModeChatCardsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(emailAccountsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('邮箱模式聊天卡片')),
      body: accounts.when(
        data: (items) => FutureBuilder(
          future: ref.read(conversationRepositoryProvider).listConversations(),
          builder: (context, snapshot) {
            final conversations = snapshot.data ?? const [];
            final hasSend = items.any((account) =>
                account.enabled &&
                (account.role == EmailAccountRole.sendOnly ||
                    account.role == EmailAccountRole.sendAndReceive));
            final hasReceive = items.any((account) =>
                account.enabled &&
                (account.role == EmailAccountRole.receiveOnly ||
                    account.role == EmailAccountRole.sendAndReceive));
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemBuilder: (context, index) {
                final conversation = conversations[index];
                final status = !hasSend && !hasReceive
                    ? '未配置邮箱'
                    : !hasSend
                        ? '没有可用发件邮箱'
                        : '可发送';
                return Card(
                  elevation: 0,
                  child: ListTile(
                    leading: const Icon(Icons.forum_outlined),
                    title: Text(conversation.title ?? '未命名会话'),
                    subtitle: Text(
                      '$status\n最近导入时间：暂无',
                      maxLines: 2,
                    ),
                  ),
                );
              },
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemCount: conversations.length,
            );
          },
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('加载失败：$error')),
      ),
    );
  }
}
