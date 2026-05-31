import 'dart:convert';

import 'package:flutter_app/core/notifications/local_notification_service.dart';
import 'package:flutter_app/core/sync/sync_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('NewMessageNotification generates JSON payload', () {
    const notification = NewMessageNotification(
      count: 2,
      conversationId: 'conversation-1',
      senderUserId: 'peer',
      messageIds: ['m1', 'm2'],
      privacyMode: NotificationPrivacyMode.hideAll,
    );

    final payload = jsonDecode(notification.toPayloadJson());

    expect(payload['type'], 'new_message');
    expect(payload['conversationId'], 'conversation-1');
    expect(payload['senderUserId'], 'peer');
    expect(payload['messageIds'], ['m1', 'm2']);
  });

  test('NotificationLaunchIntent parses payload', () {
    final intent = NotificationLaunchIntent.fromPayload(
      jsonEncode({
        'type': 'new_message',
        'conversationId': 'conversation-1',
        'messageIds': ['m1'],
      }),
    );

    expect(intent, isNotNull);
    expect(intent!.type, 'new_message');
    expect(intent.conversationId, 'conversation-1');
    expect(intent.messageIds, ['m1']);
  });

  test('NotificationLaunchIntent ignores invalid payload', () {
    expect(NotificationLaunchIntent.fromPayload('not-json'), isNull);
    expect(NotificationLaunchIntent.fromPayload(''), isNull);
  });
}
