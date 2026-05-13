import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_bottom_nav.dart';
import '../../../app/app_version.dart';
import '../../../config/api_base_url_controller.dart';
import '../../../config/api_settings_dialog.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/network/dio_factory.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../auth/data/auth_repository.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../keys/data/device_key_repository.dart';

class MyPage extends ConsumerWidget {
  const MyPage({super.key});

  Future<void> _editDisplayName(BuildContext context, WidgetRef ref) async {
    final user = ref.read(sessionControllerProvider).user;
    if (user == null) return;
    final controller = TextEditingController(text: user.displayName);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改昵称'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '昵称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || next.isEmpty) return;
    final updated =
        await ref.read(authRepositoryProvider).updateDisplayName(next);
    await ref
        .read(sessionControllerProvider.notifier)
        .setAuthenticated(updated);
  }

  Future<void> _editEmail(BuildContext context, WidgetRef ref) async {
    final user = ref.read(sessionControllerProvider).user;
    if (user == null) return;
    final emailController = TextEditingController(text: user.email);
    final passwordController = TextEditingController();
    final next = await showDialog<({String email, String password})>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改邮箱'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '新邮箱'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '当前密码'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop((
              email: emailController.text.trim(),
              password: passwordController.text,
            )),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    emailController.dispose();
    passwordController.dispose();
    if (next == null || next.email.isEmpty || next.password.isEmpty) return;
    final updated = await ref.read(authRepositoryProvider).updateEmail(
          email: next.email,
          currentPassword: next.password,
        );
    await ref
        .read(sessionControllerProvider.notifier)
        .setAuthenticated(updated);
  }

  Future<void> _editPassword(BuildContext context, WidgetRef ref) async {
    final currentController = TextEditingController();
    final nextController = TextEditingController();
    final confirmController = TextEditingController();
    final result = await showDialog<({String current, String next})>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改密码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: currentController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '当前密码'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nextController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '新密码'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: confirmController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '确认新密码'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (nextController.text != confirmController.text) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('两次输入的新密码不一致')),
                );
                return;
              }
              Navigator.of(context).pop((
                current: currentController.text,
                next: nextController.text,
              ));
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    currentController.dispose();
    nextController.dispose();
    confirmController.dispose();
    if (result == null) return;
    await ref.read(authRepositoryProvider).updatePassword(
          currentPassword: result.current,
          nextPassword: result.next,
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('密码已更新')),
      );
    }
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final deleteLocal = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('退出登录'),
            content: const Text('是否同时删除本地缓存记录和本地设备密钥？不删除时，本地密钥会保留在此设备。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('仅退出'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('删除并退出'),
              ),
            ],
          ),
        ) ??
        false;
    try {
      await ref.read(authRepositoryProvider).logout();
    } finally {
      await ref.read(sessionCookieStoreProvider).clear();
      ref.read(messageSyncControllerProvider.notifier).stop();
      if (deleteLocal) {
        try {
          await ref.read(deviceKeyRepositoryProvider).deleteLocalIdentityKey();
        } catch (_) {}
      }
      await ref.read(sessionControllerProvider.notifier).clear();
    }
    if (context.mounted) {
      context.go('/login');
    }
  }

  Future<void> _clearCache(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('清理缓存'),
            content: const Text('将清理本机聊天缓存和本机隐藏记录，不会删除服务端会话。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('清理'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await ref.read(conversationCacheRepositoryProvider).clearAll(userId);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('缓存已清理')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionControllerProvider).user;
    final syncState = ref.watch(messageSyncControllerProvider);
    final apiBaseUrl = ref.watch(apiBaseUrlControllerProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person_outline)),
              title: Text(user?.displayName ?? '未知用户'),
              subtitle: Text([
                if (user?.email != null) user!.email,
                if (user?.contactCode != null) '联络码：${user!.contactCode}',
              ].join('\n')),
              isThreeLine: user?.contactCode != null,
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: '个人信息',
            children: [
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('昵称'),
                subtitle: Text(user?.displayName ?? ''),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editDisplayName(context, ref),
              ),
            ],
          ),
          _Section(
            title: '安全设置',
            children: [
              ListTile(
                leading: const Icon(Icons.email_outlined),
                title: const Text('邮箱'),
                subtitle: Text(user?.email ?? ''),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editEmail(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('修改密码'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editPassword(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('密钥设置'),
                subtitle: const Text('设备密钥、备份、导入和二维码'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/device-keys'),
              ),
            ],
          ),
          _Section(
            title: '应用设置',
            children: [
              ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: const Text('后端 API'),
                subtitle: Text(apiBaseUrl),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showApiBaseUrlDialog(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('清理缓存'),
                subtitle: const Text('清理本机聊天缓存'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _clearCache(context, ref),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.sync),
                title: const Text('消息自动同步'),
                subtitle: Text(syncState.isRunning ? '同步运行中' : '同步未运行'),
                value: syncState.autoSyncEnabled,
                onChanged: (enabled) {
                  unawaited(
                    ref
                        .read(messageSyncControllerProvider.notifier)
                        .setInterval(
                          enabled
                              ? Duration(
                                  seconds: syncState.pollingIntervalSeconds,
                                )
                              : null,
                        ),
                  );
                },
              ),
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('软件版本'),
                subtitle: Text(appVersion),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _logout(context, ref),
            icon: const Icon(Icons.logout),
            label: const Text('退出登录'),
          ),
        ],
      ),
      bottomNavigationBar: const AppBottomNav(currentIndex: 2),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        elevation: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}
