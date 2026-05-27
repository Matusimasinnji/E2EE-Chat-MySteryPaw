import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../app/app_bottom_nav.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/network/service_connectivity.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../../security/message_crypto.dart';
import '../../keys/data/device_key_repository.dart';
import '../../keys/presentation/key_backup_helpers.dart';
import '../../contacts/data/contact_repository.dart';
import '../data/conversation_cache_repository.dart';
import '../data/conversation_dtos.dart';
import '../data/conversation_local_settings.dart';
import '../data/conversation_repository.dart';

final conversationsProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(conversationRepositoryProvider).listConversations();
});

class ConversationListPage extends ConsumerStatefulWidget {
  const ConversationListPage({super.key});

  @override
  ConsumerState<ConversationListPage> createState() =>
      _ConversationListPageState();
}

class _ConversationListPageState extends ConsumerState<ConversationListPage> {
  static const double _sheetMaxHeightFactor = 0.95; // 抽屉默认高度占比，可在此统一调整
  bool _selecting = false;
  final Set<String> _selectedConversationIds = <String>{};
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openNewConversationSheet(
      BuildContext context, WidgetRef ref) async {
    final conversation = await showModalBottomSheet<ConversationSummary>(
      context: context,
      isScrollControlled: true,
      builder: (context) => const FractionallySizedBox(
        heightFactor: _sheetMaxHeightFactor,
        child: _NewConversationSheet(),
      ),
    );

    if (context.mounted && conversation != null) {
      ref.invalidate(conversationsProvider);
      context.push('/chats/${conversation.id}');
    }
  }

  Future<void> _deleteLocalConversation(
    BuildContext context,
    WidgetRef ref,
    ConversationSummary conversation,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(conversationCacheRepositoryProvider)
        .hideConversation(userId, conversation.id);
    ref.invalidate(conversationsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已从本机删除该聊天记录')),
      );
    }
  }

  Future<void> _deleteSelectedLocalChats(
    BuildContext context,
    WidgetRef ref,
    List<ConversationSummary> conversations,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final selectedIds = Set<String>.of(_selectedConversationIds);
    if (selectedIds.isEmpty) return;
    final cache = ref.read(conversationCacheRepositoryProvider);
    for (final conversationId in selectedIds) {
      await cache.hideConversation(userId, conversationId);
    }
    setState(() {
      _selecting = false;
      _selectedConversationIds.clear();
    });
    ref.invalidate(conversationsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除 ${selectedIds.length} 条本地聊天记录')),
      );
    }
  }

  void _toggleSelection(String conversationId, bool? selected) {
    setState(() {
      if (selected == true) {
        _selectedConversationIds.add(conversationId);
      } else {
        _selectedConversationIds.remove(conversationId);
      }
      if (_selectedConversationIds.isEmpty) {
        _selecting = false;
      }
    });
  }

  void _startSelection() {
    setState(() => _selecting = true);
  }

  void _cancelSelection() {
    setState(() {
      _selecting = false;
      _selectedConversationIds.clear();
    });
  }

  Future<void> _togglePinned(
    BuildContext context,
    WidgetRef ref,
    ConversationSummary conversation,
    bool pinned,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .setPinned(userId, conversation.id, !pinned);
    ref.invalidate(conversationsProvider);
  }

  Future<void> _showChatSwipeActions(
    BuildContext context,
    WidgetRef ref,
    ConversationSummary conversation,
    bool pinned,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
              title: Text(pinned ? '取消置顶' : '置顶聊天'),
              onTap: () => Navigator.of(context).pop('pin'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('删除本地聊天记录'),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (action == 'pin') {
      if (!context.mounted) return;
      await _togglePinned(context, ref, conversation, pinned);
    } else if (action == 'delete') {
      if (!context.mounted) return;
      await _deleteLocalConversation(context, ref, conversation);
    }
  }

  Future<List<({ConversationSummary item, bool pinned})>> _loadPinnedEntries(
    WidgetRef ref,
    String? currentUserId,
    List<ConversationSummary> items,
  ) async {
    if (currentUserId == null) {
      return items.map((item) => (item: item, pinned: false)).toList();
    }
    final settings = ref.read(conversationLocalSettingsProvider);
    final entries = await Future.wait(
      items.map((item) async {
        final pinned = await settings.isPinned(currentUserId, item.id);
        return (item: item, pinned: pinned);
      }),
    );
    entries.sort((left, right) {
      if (left.pinned != right.pinned) {
        return left.pinned ? -1 : 1;
      }
      return right.item.updatedAt.compareTo(left.item.updatedAt);
    });
    return entries;
  }

  Future<List<({ConversationSummary item, bool pinned})>> _loadDisplayEntries(
    WidgetRef ref,
    String? currentUserId,
    List<ConversationSummary> items,
    String query,
  ) async {
    final entries = await _loadPinnedEntries(ref, currentUserId, items);
    final keyword = query.trim().toLowerCase();
    if (keyword.isEmpty || currentUserId == null) return entries;

    final settings = ref.read(conversationLocalSettingsProvider);
    final cache = ref.read(conversationCacheRepositoryProvider);
    final filtered = <({ConversationSummary item, bool pinned})>[];
    for (final entry in entries) {
      final item = entry.item;
      final remark = await settings.readRemark(currentUserId, item.id);
      final title = [
        item.title,
        remark,
        item.kind,
        item.id,
      ].whereType<String>().join(' ').toLowerCase();
      final plaintext = await cache.readPlaintextIndex(currentUserId, item.id);
      final plaintextMatch = plaintext.values.any(
        (value) => value.toLowerCase().contains(keyword),
      );
      if (title.contains(keyword) || plaintextMatch) {
        filtered.add(entry);
      }
    }
    return filtered;
  }

  Future<void> _showLocalSearch(
    BuildContext context,
    WidgetRef ref,
    String? currentUserId,
    List<ConversationSummary> items,
  ) async {
    _searchController.clear();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: FractionallySizedBox(
              heightFactor: _sheetMaxHeightFactor,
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
                      controller: _searchController,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setSheetState(() {}),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: '搜索聊天或本机明文记录',
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 360,
                      child: FutureBuilder<
                          List<({ConversationSummary item, bool pinned})>>(
                        future: _loadDisplayEntries(
                          ref,
                          currentUserId,
                          items,
                          _searchController.text,
                        ),
                        builder: (context, snapshot) {
                          final results = snapshot.data ?? const [];
                          if (_searchController.text.trim().isEmpty) {
                            return const Center(child: Text('输入关键词开始搜索'));
                          }
                          if (results.isEmpty) {
                            return const Center(child: Text('没有匹配的聊天'));
                          }
                          return ListView.separated(
                            itemCount: results.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final item = results[index].item;
                              return FutureBuilder<String?>(
                                future: _firstMatchingPlaintextMessageId(
                                  ref,
                                  currentUserId,
                                  item.id,
                                  _searchController.text,
                                ),
                                builder: (context, messageSnapshot) {
                                  final matchedMessageId = messageSnapshot.data;
                                  final keyword = _searchController.text.trim();
                                  return ListTile(
                                    leading: Icon(item.kind == 'group'
                                        ? Icons.groups_outlined
                                        : Icons.lock_outline),
                                    title: Text(item.title ?? item.id),
                                    subtitle: Text(matchedMessageId == null
                                        ? item.kind
                                        : '匹配到本地聊天记录'),
                                    onTap: () {
                                      Navigator.of(context).pop();
                                      final params = <String>[];
                                      if (matchedMessageId != null) {
                                        params.add(
                                            'messageId=${Uri.encodeComponent(matchedMessageId)}');
                                      }
                                      if (keyword.isNotEmpty) {
                                        params.add(
                                            'q=${Uri.encodeComponent(keyword)}');
                                      }
                                      final query = params.isEmpty
                                          ? ''
                                          : '?${params.join('&')}';
                                      context.push('/chats/${item.id}$query');
                                    },
                                  );
                                },
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              )),
        ),
      ),
    );
  }

  Future<String?> _firstMatchingPlaintextMessageId(
    WidgetRef ref,
    String? currentUserId,
    String conversationId,
    String query,
  ) async {
    final userId = currentUserId;
    final keyword = query.trim().toLowerCase();
    if (userId == null || keyword.isEmpty) return null;
    final plaintext = await ref
        .read(conversationCacheRepositoryProvider)
        .readPlaintextIndex(userId, conversationId);
    for (final entry in plaintext.entries) {
      if (entry.value.toLowerCase().contains(keyword)) {
        return entry.key;
      }
    }
    return null;
  }

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(conversationsProvider);
    await ref.read(messageSyncControllerProvider.notifier).syncNow();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(messageSyncControllerProvider, (previous, next) {
      if (previous?.lastSyncedAt != next.lastSyncedAt) {
        ref.invalidate(conversationsProvider);
      }
    });

    final conversations = ref.watch(conversationsProvider);
    final connectivity = ref.watch(serviceConnectivityProvider);
    final currentUserId = ref.watch(sessionControllerProvider).user?.id;
    final conversationItems =
        conversations.valueOrNull ?? const <ConversationSummary>[];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(
        leading: _selecting
            ? TextButton(
                onPressed: _cancelSelection,
                child: const Text('取消'),
              )
            : null,
        leadingWidth: _selecting ? 72 : null,
        centerTitle: _selecting,
        title: Column(
          crossAxisAlignment:
              _selecting ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            Text(
              _selecting ? '已选择 ${_selectedConversationIds.length} 项' : '聊天',
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
            ),
            if (!connectivity.reachable)
              Text(
                connectivity.message ?? '当前无法连接服务器',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
          ],
        ),
        actions: [
          if (!_selecting)
            IconButton(
              tooltip: '搜索聊天',
              onPressed: () => _showLocalSearch(
                context,
                ref,
                currentUserId,
                conversationItems,
              ),
              icon: const Icon(Icons.search),
            ),
          if (!_selecting)
            IconButton(
              tooltip: '新建聊天',
              onPressed: () => _openNewConversationSheet(context, ref),
              icon: const Icon(Icons.add),
            ),
          if (_selecting)
            TextButton(
              onPressed: _selectedConversationIds.isEmpty
                  ? null
                  : () => _deleteSelectedLocalChats(
                        context,
                        ref,
                        conversationItems,
                      ),
              child: Text(
                '删除',
                style: TextStyle(
                  color: _selectedConversationIds.isEmpty
                      ? null
                      : Theme.of(context).colorScheme.error,
                ),
              ),
            ),
        ],
      ),
      body: conversations.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(error.toString())),
        data: (items) {
          if (items.isEmpty) {
            return RefreshIndicator(
              onRefresh: () => _refresh(ref),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(height: MediaQuery.sizeOf(context).height * 0.24),
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline,
                          size: 56,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '还没有聊天',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '从联系人开始一段新聊天，或点击右上角 + 创建会话。',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: () =>
                              _openNewConversationSheet(context, ref),
                          icon: const Icon(Icons.add_comment_outlined),
                          label: const Text('开始聊天'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          return FutureBuilder<List<({ConversationSummary item, bool pinned})>>(
            future: _loadPinnedEntries(ref, currentUserId, items),
            builder: (context, snapshot) {
              final entries = snapshot.data ??
                  items
                      .map((item) => (item: item, pinned: false))
                      .toList(growable: false);
              final pinnedEntries = entries
                  .where((entry) => entry.pinned)
                  .toList(growable: false);
              final regularEntries = entries
                  .where((entry) => !entry.pinned)
                  .toList(growable: false);
              return RefreshIndicator(
                onRefresh: () => _refresh(ref),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                  children: [
                    if (pinnedEntries.isNotEmpty) ...[
                      const _ConversationSectionHeader(title: '置顶聊天'),
                      const SizedBox(height: 8),
                      for (final entry in pinnedEntries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _buildDismissibleConversationTile(
                            context,
                            ref,
                            currentUserId,
                            entry,
                          ),
                        ),
                      const SizedBox(height: 8),
                    ],
                    _ConversationSectionHeader(
                      title: pinnedEntries.isEmpty ? '聊天' : '全部聊天',
                    ),
                    const SizedBox(height: 8),
                    for (final entry in regularEntries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildDismissibleConversationTile(
                          context,
                          ref,
                          currentUserId,
                          entry,
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
      bottomNavigationBar: const AppBottomNav(currentIndex: 0),
    );
  }

  Widget _buildDismissibleConversationTile(
    BuildContext context,
    WidgetRef ref,
    String? currentUserId,
    ({ConversationSummary item, bool pinned}) entry,
  ) {
    final item = entry.item;
    return Align(
      alignment: Alignment.center,
      child: FractionallySizedBox(
        widthFactor: 0.94,
        child: Dismissible(
          key: ValueKey(item.id),
          direction: DismissDirection.endToStart,
           background: DecoratedBox(
             decoration: BoxDecoration(
               color: Theme.of(context).colorScheme.errorContainer,
               borderRadius: BorderRadius.circular(12),
             ),
             child: Align(
               alignment: Alignment.centerRight,
               child: Padding(
                 padding: const EdgeInsets.only(right: 20),
                 child: Icon(
                   Icons.delete_outline,
                   color: Theme.of(context).colorScheme.onErrorContainer,
                 ),
               ),
             ),
           ),
          confirmDismiss: (_) async {
            await _showChatSwipeActions(context, ref, item, entry.pinned);
            return false;
          },
          child: _ConversationTile(
            item: item,
            currentUserId: currentUserId,
            pinned: entry.pinned,
            selecting: _selecting,
            selected: _selectedConversationIds.contains(item.id),
            onSelected: (selected) => _toggleSelection(item.id, selected),
            onLongPress: _selecting ? null : _startSelection,
          ),
        ),
      ),
    );
  }
}

class _ConversationTile extends ConsumerWidget {
  const _ConversationTile({
    required this.item,
    required this.currentUserId,
    required this.pinned,
    required this.selecting,
    required this.selected,
    required this.onSelected,
    this.onLongPress,
  });

  final ConversationSummary item;
  final String? currentUserId;
  final bool pinned;
  final bool selecting;
  final bool selected;
  final ValueChanged<bool?> onSelected;
  final VoidCallback? onLongPress;

  String _formatChatTime(DateTime time) {
    final local = time.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) {
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    if (diff == 1) return '昨天';
    if (diff < 7 && now.weekday > diff) {
      const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
      return weekdays[local.weekday - 1];
    }
    return '${local.month}/${local.day}';
  }

  Future<String> _resolveTitle(WidgetRef ref) async {
    final userId = currentUserId;
    if (userId != null) {
      final remark = await ref
          .read(conversationLocalSettingsProvider)
          .readRemark(userId, item.id);
      final trimmedRemark = remark?.trim();
      if (trimmedRemark != null && trimmedRemark.isNotEmpty) {
        return trimmedRemark;
      }
    }

    if (item.kind == 'direct' && userId != null) {
      try {
        final members = await ref
            .read(conversationRepositoryProvider)
            .listMemberKeys(item.id);
        for (final member in members) {
          final displayName = member.displayName.trim();
          if (member.userId != userId && displayName.isNotEmpty) {
            return displayName;
          }
        }
      } catch (_) {}
    }

    return switch (item.kind) {
      'group' => item.title ?? '群聊',
      'temporary' => item.title ?? '临时群组',
      _ => item.title ?? '加密聊天',
    };
  }

  Future<String?> _resolvePreview(WidgetRef ref, bool unread) async {
    final userId = currentUserId;
    if (userId == null) {
      return unread ? '有新消息' : null;
    }

    final cache = ref.read(conversationCacheRepositoryProvider);
    final messages = await cache.readMessages(userId, item.id);
    if (messages.isNotEmpty) {
      final latest = messages.last;
      final plaintext = await cache.readPlaintextIndex(userId, item.id);
      final text = plaintext[latest.id]?.trim();
      if (text != null && text.isNotEmpty) {
        final prefix = latest.senderUserId == userId ? '你：' : '';
        return '$prefix$text';
      }
    }

    if (item.kind == 'temporary') {
      return '房间将在稍后关闭';
    }
    if (item.kind == 'group') {
      return unread ? '有新消息' : '群聊';
    }
    return unread ? '有新消息' : null;
  }

  List<String> _buildTags() {
    final tags = <String>[];
    if (item.kind == 'temporary') {
      tags.add('临时群组');
    } else {
      tags.add('已加密');
    }
    if (item.kind == 'group' && item.currentKeyVersion != null) {
      tags.add('群密钥 v${item.currentKeyVersion}');
    }
    return tags;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<({String title, bool unread, String? preview})>(
      future: () async {
        final title = await _resolveTitle(ref);
        final uid = currentUserId;
        if (uid == null) {
          return (
            title: title,
            unread: false,
            preview: await _resolvePreview(ref, false),
          );
        }
        final lastReadAt = await ref
            .read(conversationLocalSettingsProvider)
            .lastReadAt(uid, item.id);
        final unread = item.updatedAt.millisecondsSinceEpoch > lastReadAt;
        return (
          title: title,
          unread: unread,
          preview: await _resolvePreview(ref, unread),
        );
      }(),
      builder: (context, snapshot) {
        final data = snapshot.data ??
            (
              title: switch (item.kind) {
                'group' => item.title ?? '群聊',
                'temporary' => item.title ?? '临时群组',
                _ => item.title ?? '加密聊天',
              },
              unread: false,
              preview: null,
            );
        final icon = switch (item.kind) {
          'group' => Icons.groups_outlined,
          'temporary' => Icons.timer_outlined,
          _ => Icons.person_outline,
        };
        final tags = _buildTags();
        final avatarText = data.title.trim().isEmpty ? '?' : data.title.trim().substring(0, 1).toUpperCase();
        return Card(
          elevation: 0,
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF1C1C1E)
              : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide.none,
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            leading: selecting
                ? Checkbox(value: selected, onChanged: onSelected)
                : CircleAvatar(
                    backgroundColor:
                        Theme.of(context).colorScheme.primaryContainer,
                    child: item.kind == 'direct'
                        ? Text(
                            avatarText,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onPrimaryContainer,
                            ),
                          )
                        : Icon(
                            icon,
                            color: Theme.of(context).colorScheme.onPrimaryContainer,
                          ),
                  ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    data.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _formatChatTime(item.updatedAt),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.preview ?? (data.unread ? '有新消息' : ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in tags)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              tag,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (data.unread)
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                  ),
                Icon(
                  pinned ? Icons.push_pin : Icons.chevron_right,
                  size: pinned ? 18 : 24,
                ),
              ],
            ),
            onLongPress: onLongPress,
            onTap: selecting
                ? () => onSelected(!selected)
                : () async {
                    final uid = currentUserId;
                    if (uid != null) {
                      await ref
                          .read(conversationLocalSettingsProvider)
                          .markReadNow(uid, item.id);
                    }
                    if (context.mounted) context.push('/chats/${item.id}');
                  },
          ),
        );
      },
    );
  }
}

class _ConversationSectionHeader extends StatelessWidget {
  const _ConversationSectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall,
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
  final List<UserSearchResult> _selected = [];
  bool _searching = false;
  String? _creatingUserId;
  bool _creatingGroup = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _emailController.text.trim();
    if (query.length < 3) {
      setState(() => _error = '请输入至少 3 个字符');
      return;
    }

    setState(() {
      _searching = true;
      _error = null;
    });

    try {
      final repository = ref.read(conversationRepositoryProvider);
      final results = [
        await repository.resolveUser(kind: 'contactCode', value: query)
      ];
      if (mounted) {
        setState(() => _results = results);
      }
    } on AppError catch (error) {
      if (mounted) {
        setState(() => _error = error.code == 'INVALID_KEY_ENVELOPES'
            ? '群成员设备密钥不完整或不可验证。请让相关成员先上传设备密钥后再重试。'
            : error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  ({String kind, String value})? _parseContactQr(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          decoded['kind'] == 'e2ee-contact-v1') {
        final type = decoded['type']?.toString();
        final value = decoded['value']?.toString().trim();
        if (value == null || value.isEmpty) {
          return null;
        }
        if (type == 'email') {
          return (kind: 'email', value: value);
        }
        if (type == 'contactCode') {
          return (kind: 'contactCode', value: value);
        }
      }
    } catch (_) {}
    return null;
  }

  String? _firstQrValue(BarcodeCapture? capture) {
    if (capture == null) {
      return null;
    }
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  Future<String?> _scanContactQrFromCamera() async {
    final controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      formats: const [BarcodeFormat.qrCode],
    );
    var handled = false;
    try {
      return await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.black,
        builder: (context) => SafeArea(
          child: SizedBox(
            height: 520,
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          '扫描联系人二维码',
                          style: TextStyle(color: Colors.white, fontSize: 18),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
                Expanded(
                  child: MobileScanner(
                    controller: controller,
                    fit: BoxFit.contain,
                    onDetect: (capture) async {
                      if (handled) return;
                      final raw = _firstQrValue(capture);
                      if (raw == null) return;
                      handled = true;
                      await controller.stop();
                      if (context.mounted) {
                        Navigator.of(context).pop(raw);
                      }
                    },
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

  Future<void> _scanContactQr() async {
    final raw = await _scanContactQrFromCamera();
    if (raw == null) return;
    await _resolveScannedContact(raw);
  }

  Future<void> _pickContactQr() async {
    final picked = await KeyBackupFileHelper.pickImageFromGallery();
    if (picked == null) return;
    final controller = MobileScannerController(
      autoStart: false,
      formats: const [BarcodeFormat.qrCode],
    );
    try {
      final capture = await controller.analyzeImage(picked.path);
      final raw = _firstQrValue(capture);
      if (raw == null) {
        setState(() => _error = '未识别到联系人二维码');
        return;
      }
      await _resolveScannedContact(raw);
    } finally {
      await controller.dispose();
    }
  }

  Future<void> _resolveScannedContact(String raw) async {
    final parsed = _parseContactQr(raw);
    if (parsed == null) {
      setState(() => _error = '二维码不是有效的联系人二维码');
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final user = await ref.read(conversationRepositoryProvider).resolveUser(
            kind: parsed.kind,
            value: parsed.value,
          );
      if (mounted) {
        setState(() {
          _emailController.text = parsed.value;
          _results = [user];
        });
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
      final currentUserId = ref.read(sessionControllerProvider).user?.id;
      if (currentUserId != null) {
        await ref.read(contactRepositoryProvider).addEntry(
              currentUserId,
              ContactEntry.fromUser(user).copyWith(
                conversationId: conversation.id,
              ),
            );
        await ref
            .read(conversationLocalSettingsProvider)
            .writeRemark(currentUserId, conversation.id, user.displayName);
        ref.invalidate(contactsProvider);
      }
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

  void _toggleSelected(UserSearchResult user) {
    setState(() {
      final existing = _selected.indexWhere((item) => item.id == user.id);
      if (existing >= 0) {
        _selected.removeAt(existing);
      } else {
        _selected.add(user);
      }
    });
  }

  Future<void> _createGroup() async {
    if (_selected.isEmpty) {
      setState(() => _error = '请至少选择 1 位成员');
      return;
    }
    setState(() {
      _creatingGroup = true;
      _error = null;
    });

    ConversationSummary? createdConversation;
    try {
      final repository = ref.read(conversationRepositoryProvider);
      final title = _selected.map((user) => user.displayName).join(', ');
      final conversation = await repository.createGroupConversation(
        title: title.length > 120 ? title.substring(0, 120) : title,
        memberUserIds: _selected.map((user) => user.id).toList(),
      );
      createdConversation = conversation;
      final members = await repository.listMemberKeys(
        conversation.id,
        verifySignatures: false,
      );
      final localRecord = await ref.read(identityKeyManagerProvider).read();
      final senderDeviceId = localRecord?.serverDeviceId;
      final currentUserId = ref.read(sessionControllerProvider).user?.id;
      if (senderDeviceId == null ||
          senderDeviceId.isEmpty ||
          currentUserId == null) {
        throw const AppError('Upload this device public key first.');
      }
      final missingMembers = members
          .where((member) =>
              member.removedAt == null &&
              member.devices.where((device) => device.isActive).isEmpty)
          .map((member) =>
              member.displayName.isEmpty ? member.userId : member.displayName)
          .toList(growable: false);
      if (missingMembers.isNotEmpty) {
        throw AppError(
          '以下成员缺少可用设备密钥，暂时无法建群：${missingMembers.join('、')}',
        );
      }
      final crypto = MessageCryptoService(
        identityKeyManager: ref.read(identityKeyManagerProvider),
        groupKeyStore: ref.read(groupKeyStoreProvider),
      );
      final nextKeyVersion = (conversation.currentKeyVersion ?? 0) + 1;
      final envelopes = await crypto.createGroupKeyEnvelopes(
        conversationId: conversation.id,
        keyVersion: nextKeyVersion,
        senderUserId: currentUserId,
        members: members,
      );
      await repository.createGroupKeyVersion(
        conversationId: conversation.id,
        keyVersion: nextKeyVersion,
        senderDeviceId: senderDeviceId,
        reason: 'security_rotation',
        keyEnvelopes: envelopes,
      );
      if (mounted) {
        Navigator.of(context).pop(conversation);
      }
    } on AppError catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
      if (error.code == 'INVALID_KEY_ENVELOPES' &&
          createdConversation != null) {
        try {
          await ref
              .read(conversationRepositoryProvider)
              .dissolveConversation(createdConversation.id);
        } catch (_) {}
      }
    } on StateError catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
      if (createdConversation != null) {
        try {
          await ref
              .read(conversationRepositoryProvider)
              .dissolveConversation(createdConversation.id);
        } catch (_) {}
      }
    } finally {
      if (mounted) {
        setState(() => _creatingGroup = false);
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
            Text('新建聊天', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              '点击联系人可创建一对一聊天；选择多人可创建群聊。',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      labelText: '输入联络码或 email',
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
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _searching ? null : _scanContactQr,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('扫码添加'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _searching ? null : _pickContactQr,
                    icon: const Icon(Icons.photo_library),
                    label: const Text('相册导入'),
                  ),
                ),
              ],
            ),
            if (_selected.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final user in _selected)
                    InputChip(
                      avatar: const Icon(Icons.group_outlined, size: 18),
                      label: Text(user.displayName),
                      onDeleted: () => _toggleSelected(user),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _creatingGroup ? null : _createGroup,
                icon: _creatingGroup
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.group_add_outlined),
                label: Text('创建群聊（${_selected.length + 1} 人）'),
              ),
            ],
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
                        final selected =
                            _selected.any((item) => item.id == user.id);
                        return ListTile(
                          leading: CircleAvatar(
                            child: Icon(
                              selected
                                  ? Icons.check_circle
                                  : Icons.person_outline,
                            ),
                          ),
                          title: Text(user.displayName),
                          subtitle: Text(
                            selected ? '已加入群聊候选 · ${user.email}' : user.email,
                          ),
                          selected: selected,
                          onTap: () => _toggleSelected(user),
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
