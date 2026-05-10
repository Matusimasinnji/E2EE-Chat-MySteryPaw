import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/sync/message_sync_controller.dart';
import '../../../core/errors/app_error.dart';
import '../data/conversation_dtos.dart';
import '../data/conversation_repository.dart';

final conversationsProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(conversationRepositoryProvider).listConversations();
});

class ConversationListPage extends ConsumerWidget {
  const ConversationListPage({super.key});

  Future<void> _openNewConversationSheet(
      BuildContext context, WidgetRef ref) async {
    final conversation = await showModalBottomSheet<ConversationSummary>(
      context: context,
      isScrollControlled: true,
      builder: (context) => const _NewConversationSheet(),
    );

    if (context.mounted && conversation != null) {
      ref.invalidate(conversationsProvider);
      context.push('/chats/${conversation.id}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(messageSyncControllerProvider, (previous, next) {
      if (previous?.lastSyncedAt != next.lastSyncedAt) {
        ref.invalidate(conversationsProvider);
      }
    });

    final conversations = ref.watch(conversationsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: [
          IconButton(
            tooltip: 'Device keys',
            onPressed: () => context.push('/device-keys'),
            icon: const Icon(Icons.vpn_key_outlined),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: conversations.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(error.toString())),
        data: (items) {
          if (items.isEmpty) {
            return const Center(child: Text('暂无会话'));
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = items[index];
              return ListTile(
                title: Text(item.title ?? 'Encrypted conversation'),
                subtitle: Text('Updated ${item.updatedAt.toLocal()}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/chats/${item.id}'),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openNewConversationSheet(context, ref),
        icon: const Icon(Icons.add_comment_outlined),
        label: const Text('新建会话'),
      ),
    );
  }
}

class _NewConversationSheet extends ConsumerStatefulWidget {
  const _NewConversationSheet();

  @override
  ConsumerState<_NewConversationSheet> createState() =>
      _NewConversationSheetState();
}

class _NewConversationSheetState extends ConsumerState<_NewConversationSheet> {
  final _emailController = TextEditingController();
  List<UserSearchResult> _results = const [];
  bool _searching = false;
  String? _creatingUserId;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final email = _emailController.text.trim();
    if (email.length < 3) {
      setState(() => _error = '请输入至少 3 个字符');
      return;
    }

    setState(() {
      _searching = true;
      _error = null;
    });

    try {
      final results = await ref
          .read(conversationRepositoryProvider)
          .searchUsersByEmail(email);
      if (mounted) {
        setState(() => _results = results);
      }
    } on AppError catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  Future<void> _create(UserSearchResult user) async {
    setState(() {
      _creatingUserId = user.id;
      _error = null;
    });

    try {
      final conversation = await ref
          .read(conversationRepositoryProvider)
          .createOneToOneConversation(user);
      if (mounted) {
        Navigator.of(context).pop(conversation);
      }
    } on AppError catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _creatingUserId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('新建一对一会话', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      labelText: '按 email 搜索用户',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onSubmitted: (_) {
                      if (!_searching) {
                        _search();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _searching ? null : _search,
                  child: _searching
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('搜索'),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: _results.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: Text('暂无搜索结果')),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: _results.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final user = _results[index];
                        final creating = _creatingUserId == user.id;
                        return ListTile(
                          leading: const CircleAvatar(
                              child: Icon(Icons.person_outline)),
                          title: Text(user.displayName),
                          subtitle: Text(user.email),
                          trailing: IconButton.filledTonal(
                            tooltip: '创建会话',
                            onPressed: creating ? null : () => _create(user),
                            icon: creating
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.chat_bubble_outline),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
