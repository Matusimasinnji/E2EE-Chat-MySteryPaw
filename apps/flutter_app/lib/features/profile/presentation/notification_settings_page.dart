import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/notifications/foreground_sync_service_bridge.dart';
import '../../../core/notifications/local_notification_service.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../../core/sync/sync_settings.dart';
import '../../conversations/data/conversation_repository.dart';
import '../../settings/presentation/widgets/settings_group.dart';
import '../../settings/presentation/widgets/test_action_row.dart';

class NotificationSettingsPage extends ConsumerStatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  ConsumerState<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState
    extends ConsumerState<NotificationSettingsPage> {
  late Future<_NotificationSettingsSnapshot> _snapshotFuture;
  bool _testingLocal = false;
  bool _testingTap = false;

  @override
  void initState() {
    super.initState();
    _snapshotFuture = _load();
  }

  Future<_NotificationSettingsSnapshot> _load() async {
    final settings = await ref.read(syncSettingsRepositoryProvider).load();
    final permission = await ref
        .read(localNotificationServiceProvider)
        .areNotificationsEnabled();
    final foregroundRunning =
        await ref.read(foregroundSyncServiceBridgeProvider).isRunning();
    return _NotificationSettingsSnapshot(
      settings: settings,
      notificationsAllowed: permission,
      foregroundServiceRunning: foregroundRunning,
    );
  }

  void _refresh() {
    setState(() {
      _snapshotFuture = _load();
    });
  }

  Future<void> _save(SyncSettings settings) async {
    await ref.read(syncSettingsRepositoryProvider).save(settings);
    final controller = ref.read(messageSyncControllerProvider.notifier);
    await controller.setNotificationsEnabled(settings.notificationsEnabled);
    await controller
        .setNotificationPrivacyMode(settings.notificationPrivacyMode);
    await controller.setBackgroundRealtimeSyncEnabled(
      settings.backgroundRealtimeSyncEnabled,
    );
    _refresh();
  }

  Future<void> _setBackgroundRealtime(
    SyncSettings settings,
    bool enabled,
  ) async {
    final next = settings.copyWith(backgroundRealtimeSyncEnabled: enabled);
    await ref.read(syncSettingsRepositoryProvider).save(next);
    await ref
        .read(messageSyncControllerProvider.notifier)
        .setBackgroundRealtimeSyncEnabled(enabled);
    final bridge = ref.read(foregroundSyncServiceBridgeProvider);
    final ok = enabled ? await bridge.start() : await bridge.stop();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enabled
              ? ok
                  ? '后台实时同步已开启'
                  : '已保存设置，当前平台暂未启动前台服务'
              : '后台实时同步已关闭',
        ),
      ),
    );
    _refresh();
  }

  Future<void> _testLocalNotification() async {
    final proceed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('测试本地通知'),
            content: const Text('请点击确认后返回桌面，App 会等待 3 秒再发送测试通知。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('确认，3 秒后发送'),
              ),
            ],
          ),
        ) ??
        false;
    if (!proceed) return;
    setState(() => _testingLocal = true);
    await Future<void>.delayed(const Duration(seconds: 3));
    final ok =
        await ref.read(localNotificationServiceProvider).showTestNotification();
    if (!mounted) return;
    setState(() => _testingLocal = false);
    _showResult(
      title: '测试通知',
      success: ok,
      message: ok ? '已触发本地测试通知' : '测试通知发送失败',
      detail:
          ok ? '如果系统通知权限已开启，你应该能在通知中心看到一条测试消息。' : '请检查系统通知权限，或查看设备是否限制了应用通知。',
    );
    _refresh();
  }

  Future<void> _testTapNotification() async {
    final proceed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('测试通知点击'),
            content: const Text('请点击确认后返回桌面，App 会等待 3 秒再发送带跳转数据的测试通知。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('确认，3 秒后发送'),
              ),
            ],
          ),
        ) ??
        false;
    if (!proceed) return;
    setState(() => _testingTap = true);
    await Future<void>.delayed(const Duration(seconds: 3));
    String? conversationId;
    try {
      final conversations =
          await ref.read(conversationRepositoryProvider).listConversations();
      if (conversations.isNotEmpty) {
        conversationId = conversations.first.id;
      }
    } catch (_) {
      conversationId = null;
    }
    final ok = await ref
        .read(localNotificationServiceProvider)
        .showTestTapNotification(conversationId: conversationId);
    if (!mounted) return;
    setState(() => _testingTap = false);
    _showResult(
      title: '测试通知点击',
      success: ok,
      message: ok ? '已发送带跳转数据的测试通知' : '测试通知点击发送失败',
      detail: conversationId == null
          ? '当前没有可用会话，点击通知会回到聊天列表。'
          : '点击通知后会尝试进入一个已有会话。',
    );
  }

  Future<void> _showResult({
    required String title,
    required bool success,
    required String message,
    String? detail,
  }) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  success ? Icons.check_circle_outline : Icons.error_outline,
                  color: success
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(message)),
              ],
            ),
            if (detail != null && detail.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(detail),
            ],
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  void _showBatteryGuidance() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: const [
            Text(
              '后台运行提示',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 12),
            Text('小米 / Redmi：请允许自启动、后台运行、锁定后台。'),
            SizedBox(height: 8),
            Text('OPPO / realme / OnePlus：请允许后台运行和自启动。'),
            SizedBox(height: 8),
            Text('vivo / iQOO：请允许后台高耗电和自启动。'),
            SizedBox(height: 8),
            Text('华为 / 荣耀：请允许应用启动管理中的自动启动、关联启动、后台活动。'),
            SizedBox(height: 8),
            Text('三星：请将应用加入不受限制电池使用。'),
            SizedBox(height: 16),
            Text('这些设置不会改变端到端加密协议，只影响 Android 后台轮询是否更及时。'),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/me');
            }
          },
        ),
        title: const Text('消息通知设置'),
      ),
      body: FutureBuilder<_NotificationSettingsSnapshot>(
        future: _snapshotFuture,
        builder: (context, snapshot) {
          final data = snapshot.data ??
              const _NotificationSettingsSnapshot(
                settings: SyncSettings.defaultSettings,
                notificationsAllowed: false,
                foregroundServiceRunning: false,
              );
          final settings = data.settings;
          final syncState = ref.watch(messageSyncControllerProvider);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SettingsGroup(
                title: '',
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.notifications_outlined),
                    title: const Text('消息通知'),
                    subtitle: const Text('关闭后不会弹出新消息通知'),
                    value: settings.notificationsEnabled,
                    onChanged: (value) => unawaited(
                      _save(settings.copyWith(notificationsEnabled: value)),
                    ),
                  ),
                  SettingsRow(
                    title: '通知隐私',
                    subtitle:
                        _privacyModeText(settings.notificationPrivacyMode),
                    leading: const Icon(Icons.privacy_tip_outlined),
                    onTap: () => _choosePrivacyMode(settings),
                  ),
                  if (settings.notificationPrivacyMode ==
                      NotificationPrivacyMode.customContent)
                    SettingsRow(
                      title: '自定义通知内容',
                      subtitle:
                          '${settings.customNotificationTitle} / ${settings.customNotificationBody}',
                      leading: const Icon(Icons.edit_notifications_outlined),
                      onTap: () => _editCustomNotificationContent(settings),
                    ),
                ],
              ),
              SettingsGroup(
                title: '',
                children: [
                  TestActionRow(
                    title: '测试本地通知',
                    subtitle: '验证 Android 本地通知权限和通道是否可用',
                    icon: Icons.notifications_active_outlined,
                    busy: _testingLocal,
                    onPressed: _testingLocal
                        ? null
                        : () => unawaited(_testLocalNotification()),
                  ),
                  TestActionRow(
                    title: '测试通知点击',
                    subtitle: '发送带跳转数据的通知，点击后进入会话或聊天列表',
                    icon: Icons.touch_app_outlined,
                    busy: _testingTap,
                    onPressed: _testingTap
                        ? null
                        : () => unawaited(_testTapNotification()),
                  ),
                ],
              ),
              SettingsGroup(
                title: '',
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.sync_outlined),
                    title: const Text('后台实时同步'),
                    subtitle: const Text('开启后使用 Android 前台服务提高后台轮询及时性'),
                    value: settings.backgroundRealtimeSyncEnabled,
                    onChanged: (value) =>
                        unawaited(_setBackgroundRealtime(settings, value)),
                  ),
                  SettingsRow(
                    title: '轮询间隔',
                    subtitle: _intervalText(settings.pollingIntervalSeconds),
                    leading: const Icon(Icons.timer_outlined),
                    onTap: () => _chooseInterval(settings),
                  ),
                  SettingsRow(
                    title: '通知权限',
                    subtitle: data.notificationsAllowed
                        ? '系统通知权限已开启'
                        : '系统通知权限未开启或不可用',
                    leading: const Icon(Icons.fact_check_outlined),
                  ),
                  SettingsRow(
                    title: '后台同步状态',
                    subtitle: data.foregroundServiceRunning
                        ? '前台服务运行中'
                        : syncState.isRunning
                            ? 'Dart 同步运行中，部分系统后台仍可能冻结'
                            : '自动同步未运行',
                    leading: const Icon(Icons.run_circle_outlined),
                  ),
                  SettingsRow(
                    title: '电池优化与后台限制',
                    subtitle: '查看各 Android 厂商后台运行建议',
                    leading: const Icon(Icons.battery_alert_outlined),
                    onTap: _showBatteryGuidance,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _choosePrivacyMode(SyncSettings settings) async {
    final mode = await showModalBottomSheet<NotificationPrivacyMode>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: NotificationPrivacyMode.values
              .where((mode) => mode != NotificationPrivacyMode.showPreview)
              .map(
                (mode) => ListTile(
                  leading: Icon(
                    mode == settings.notificationPrivacyMode
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                  ),
                  title: Text(_privacyModeText(mode)),
                  subtitle: Text(_privacyModeDescription(mode)),
                  onTap: () => Navigator.of(context).pop(mode),
                ),
              )
              .toList(growable: false),
        ),
      ),
    );
    if (mode == null) return;
    await _save(settings.copyWith(notificationPrivacyMode: mode));
  }

  Future<void> _chooseInterval(SyncSettings settings) async {
    final seconds = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: SyncSettings.allowedPollingIntervals
              .map(
                (seconds) => ListTile(
                  leading: Icon(
                    seconds == settings.pollingIntervalSeconds
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                  ),
                  title: Text(_intervalText(seconds)),
                  subtitle: Text(
                    seconds <= 10 ? '测试或实时模式，可能增加耗电' : '常规后台同步间隔',
                  ),
                  onTap: () => Navigator.of(context).pop(seconds),
                ),
              )
              .toList(growable: false),
        ),
      ),
    );
    if (seconds == null) return;
    await ref
        .read(messageSyncControllerProvider.notifier)
        .setInterval(Duration(seconds: seconds));
    _refresh();
  }

  Future<void> _editCustomNotificationContent(SyncSettings settings) async {
    final titleController = TextEditingController(
      text: settings.customNotificationTitle,
    );
    final bodyController = TextEditingController(
      text: settings.customNotificationBody,
    );
    final next = await showModalBottomSheet<({String title, String body})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final bottom = MediaQuery.viewInsetsOf(context).bottom;
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  maxLength: 24,
                  decoration: const InputDecoration(
                    labelText: '通知标题',
                    prefixIcon: Icon(Icons.title),
                  ),
                ),
                TextField(
                  controller: bodyController,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: '通知内容',
                    prefixIcon: Icon(Icons.short_text),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      Navigator.of(context).pop((
                        title: titleController.text.trim(),
                        body: bodyController.text.trim(),
                      ));
                    },
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    titleController.dispose();
    bodyController.dispose();
    if (next == null) return;
    await _save(
      settings.copyWith(
        customNotificationTitle: next.title.isEmpty
            ? SyncSettings.defaultSettings.customNotificationTitle
            : next.title,
        customNotificationBody: next.body.isEmpty
            ? SyncSettings.defaultSettings.customNotificationBody
            : next.body,
      ),
    );
  }

  String _privacyModeText(NotificationPrivacyMode mode) {
    switch (mode) {
      case NotificationPrivacyMode.hideAll:
        return '隐藏全部内容';
      case NotificationPrivacyMode.showConversation:
        return '显示会话有新消息';
      case NotificationPrivacyMode.customContent:
        return '自定义消息通知内容';
      case NotificationPrivacyMode.showPreview:
        return '显示本地预览';
    }
  }

  String _privacyModeDescription(NotificationPrivacyMode mode) {
    switch (mode) {
      case NotificationPrivacyMode.hideAll:
        return '仅显示收到几条新消息。';
      case NotificationPrivacyMode.showConversation:
        return '提示某会话收到新消息，不显示明文。';
      case NotificationPrivacyMode.customContent:
        return '使用你设置的固定标题和内容，不包含消息明文。';
      case NotificationPrivacyMode.showPreview:
        return '只有本地安全预览可用时显示，否则自动隐藏。';
    }
  }

  String _intervalText(int seconds) {
    if (seconds == 300) return '300 秒（后台省电）';
    return '$seconds 秒';
  }
}

class _NotificationSettingsSnapshot {
  const _NotificationSettingsSnapshot({
    required this.settings,
    required this.notificationsAllowed,
    required this.foregroundServiceRunning,
  });

  final SyncSettings settings;
  final bool notificationsAllowed;
  final bool foregroundServiceRunning;
}
