import 'package:flutter_app/features/email_mode/data/mail_inner_payload_models.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('message payload JSON roundtrip', () {
    final payload = MailMessageInnerPayload(
      conversationId: 'conv_1',
      conversationEpoch: 1,
      messageSeq: 10,
      previousEnvelopeHash: 'sha256:prev',
      senderUserId: 'user_a',
      senderDeviceId: 'device_a',
      recipientUserIds: const ['user_b'],
      keyVersion: 1,
      message: const {
        'kind': 'text',
        'messageId': 'msg_1',
        'body': 'hello',
        'attachments': <Object?>[],
      },
      antiReplay: const {
        'innerPackageId': 'inner_1',
        'createdAt': 1770000000000,
      },
    );

    final parsed = MailInnerPayload.fromJson(
      Map<String, dynamic>.from(payload.toJson()),
    ).toTyped();

    expect(parsed, isA<MailMessageInnerPayload>());
    final message = parsed as MailMessageInnerPayload;
    expect(message.messageId, 'msg_1');
    expect(message.plaintextBody, 'hello');
    expect(message.toJson(), payload.toJson());
  });

  test('receipt payload JSON roundtrip', () {
    final payload = MailReceiptInnerPayload(
      conversationId: 'conv_1',
      receivedSeq: 10,
      receivedEnvelopeHash: 'sha256:env',
      receiverUserId: 'user_b',
      receiverDeviceId: 'device_b',
      receivedAt: 1770000000000,
    );

    final parsed = MailInnerPayload.fromJson(
      Map<String, dynamic>.from(payload.toJson()),
    ).toTyped();

    expect(parsed, isA<MailReceiptInnerPayload>());
    expect((parsed as MailReceiptInnerPayload).receivedSeq, 10);
    expect(parsed.toJson(), payload.toJson());
  });

  test('unsupported type throws', () {
    expect(
      () => MailInnerPayload.fromJson({'innerType': 'unsupported'}).toTyped(),
      throwsA(isA<FormatException>()),
    );
  });
}
