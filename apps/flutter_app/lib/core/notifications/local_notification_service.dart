import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sync/sync_settings.dart';

final notificationLaunchIntentProvider =
    StateProvider<NotificationLaunchIntent?>((ref) => null);

final localNotificationServiceProvider = Provider<LocalNotificationService>(
  (ref) => LocalNotificationService(
    onLaunchIntent: (intent) {
      ref.read(notificationLaunchIntentProvider.notifier).state = intent;
    },
  ),
);

class NewMessageNotification {
  const NewMessageNotification({
    required this.count,
    required this.messageIds,
    this.conversationId,
    this.senderUserId,
    this.title,
    this.body,
    this.privacyMode = NotificationPrivacyMode.hideAll,
    this.payload,
  });

  final int count;
  final String? conversationId;
  final String? senderUserId;
  final List<String> messageIds;
  final String? title;
  final String? body;
  final NotificationPrivacyMode privacyMode;
  final Map<String, Object?>? payload;

  String get resolvedTitle => title ?? '匿爪';

  String get resolvedBody {
    if (body != null && body!.trim().isNotEmpty) return body!;
    switch (privacyMode) {
      case NotificationPrivacyMode.showConversation:
        return '某会话收到新消息';
      case NotificationPrivacyMode.customContent:
      case NotificationPrivacyMode.showPreview:
      case NotificationPrivacyMode.hideAll:
        return count > 1 ? '收到 $count 条新消息' : '收到 1 条新消息';
    }
  }

  String toPayloadJson() {
    final data = <String, Object?>{
      'type': 'new_message',
      'conversationId': conversationId,
      'senderUserId': senderUserId,
      'messageIds': messageIds,
      ...?payload,
    }..removeWhere((_, value) => value == null);
    return jsonEncode(data);
  }
}

class NotificationLaunchIntent {
  const NotificationLaunchIntent({
    required this.type,
    this.conversationId,
    this.messageIds = const [],
  });

  final String type;
  final String? conversationId;
  final List<String> messageIds;

  static NotificationLaunchIntent? fromPayload(String? payload) {
    if (payload == null || payload.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) return null;
      final messages = decoded['messageIds'];
      return NotificationLaunchIntent(
        type: decoded['type']?.toString() ?? 'unknown',
        conversationId: decoded['conversationId']?.toString(),
        messageIds: messages is List
            ? messages.map((value) => value.toString()).toList(growable: false)
            : const [],
      );
    } catch (_) {
      return null;
    }
  }
}

class LocalNotificationService {
  LocalNotificationService({this.onLaunchIntent});

  static const messagesChannelId = 'messages';
  static const testChannelId = 'test_notifications';
  static const backgroundSyncChannelId = 'background_sync';

  final void Function(NotificationLaunchIntent intent)? onLaunchIntent;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    const settings = InitializationSettings(android: android, iOS: ios);
    try {
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );
      await _createAndroidChannels();
      await requestPermission();
      await _readLaunchIntent();
      _initialized = true;
    } catch (_) {
      _initialized = true;
    }
  }

  Future<bool> requestPermission() async {
    try {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final androidGranted =
          await androidPlugin?.requestNotificationsPermission();
      final iosPlugin = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      final iosGranted = await iosPlugin?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return androidGranted ?? iosGranted ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> areNotificationsEnabled() async {
    await initialize();
    try {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final androidEnabled = await androidPlugin?.areNotificationsEnabled();
      if (androidEnabled != null) return androidEnabled;
      final iosPlugin = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      final iosEnabled = await iosPlugin?.checkPermissions();
      return iosEnabled?.isEnabled ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> showNewMessages(NewMessageNotification notification) async {
    if (notification.count <= 0) return;
    await initialize();
    const androidDetails = AndroidNotificationDetails(
      messagesChannelId,
      '消息通知',
      channelDescription: '后台收到新消息时显示通知',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      ticker: 'new messages',
      category: AndroidNotificationCategory.message,
    );
    const iosDetails = DarwinNotificationDetails();
    try {
      await _plugin.show(
        _notificationIdForConversation(notification.conversationId),
        notification.resolvedTitle,
        notification.resolvedBody,
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: notification.toPayloadJson(),
      );
    } catch (_) {}
  }

  Future<bool> showTestNotification() async {
    await initialize();
    const androidDetails = AndroidNotificationDetails(
      testChannelId,
      '通知测试',
      channelDescription: '用于验证本机消息通知是否可用',
      importance: Importance.high,
      priority: Priority.high,
      ticker: 'notification test',
    );
    const iosDetails = DarwinNotificationDetails();
    try {
      await _plugin.show(
        9001,
        '匿爪测试通知',
        '如果你看到这条通知，说明本地通知可用',
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> showTestTapNotification({String? conversationId}) async {
    await initialize();
    final payload = conversationId == null || conversationId.isEmpty
        ? jsonEncode({'type': 'open_chats'})
        : jsonEncode({
            'type': 'new_message',
            'conversationId': conversationId,
            'messageIds': ['test-message'],
          });
    const androidDetails = AndroidNotificationDetails(
      testChannelId,
      '通知测试',
      channelDescription: '用于验证本机消息通知是否可用',
      importance: Importance.high,
      priority: Priority.high,
      ticker: 'notification tap test',
    );
    const iosDetails = DarwinNotificationDetails();
    try {
      await _plugin.show(
        9002,
        '匿爪测试通知',
        '点击后会尝试打开对应会话',
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: payload,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _createAndroidChannels() async {
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;
    await androidPlugin.createNotificationChannel(
      const AndroidNotificationChannel(
        messagesChannelId,
        '消息通知',
        description: '后台收到新消息时显示通知',
        importance: Importance.defaultImportance,
      ),
    );
    await androidPlugin.createNotificationChannel(
      const AndroidNotificationChannel(
        testChannelId,
        '通知测试',
        description: '用于验证本机消息通知是否可用',
        importance: Importance.high,
      ),
    );
  }

  Future<void> _readLaunchIntent() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details?.didNotificationLaunchApp == true && response != null) {
      _handleNotificationResponse(response);
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    final intent = NotificationLaunchIntent.fromPayload(response.payload);
    if (intent != null) onLaunchIntent?.call(intent);
  }

  int _notificationIdForConversation(String? conversationId) {
    if (conversationId == null || conversationId.isEmpty) return 1001;
    var hash = 0;
    for (final unit in conversationId.codeUnits) {
      hash = 0x1fffffff & (hash + unit);
      hash = 0x1fffffff & (hash + ((0x0007ffff & hash) << 10));
      hash ^= hash >> 6;
    }
    hash = 0x1fffffff & (hash + ((0x03ffffff & hash) << 3));
    hash ^= hash >> 11;
    hash = 0x1fffffff & (hash + ((0x00003fff & hash) << 15));
    return 10000 + (hash % 100000);
  }
}

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) {}
