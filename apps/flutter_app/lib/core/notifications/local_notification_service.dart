import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final localNotificationServiceProvider = Provider<LocalNotificationService>(
  (ref) => LocalNotificationService(),
);

class LocalNotificationService {
  LocalNotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    try {
      await _plugin.initialize(settings);
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
      _initialized = true;
    } catch (_) {
      _initialized = true;
    }
  }

  Future<void> showNewMessages(int count) async {
    await initialize();
    const androidDetails = AndroidNotificationDetails(
      'messages',
      '消息通知',
      channelDescription: '后台收到新消息时显示通知',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      ticker: 'new messages',
    );
    try {
      await _plugin.show(
        1001,
        '匿爪',
        count > 1 ? '收到 $count 条新消息' : '收到 1 条新消息',
        const NotificationDetails(android: androidDetails),
      );
    } catch (_) {}
  }
}
