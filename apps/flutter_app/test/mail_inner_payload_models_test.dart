import 'package:flutter_app/features/email_mode/data/mail_inner_payload_models.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = MailInnerPayloadParser();

  test('parses message payload', () {
    final payload = parser.parse({
      'innerType': 'message',
      'conversationId': 'conv_1',
      'conversationEpoch': 3,
      'messageSeq': 128,
      'previousEnvelopeHash': 'sha256:prev',
      'senderUserId': 'user_a',
      'senderDeviceId': 'dev_a',
      'recipientUserIds': ['user_b'],
      'keyVersion': 5,
      'message': {
        'kind': 'text',
        'body': 'cipher-inner-body',
        'attachments': [],
      },
      'receiptPolicy': {
        'requestReceipt': true,
        'receiptMode': 'manual',
      },
      'antiReplay': {
        'innerPackageId': 'inner_1',
        'createdAt': 1770000000000,
      },
    });

    expect(payload, isA<MailMessageInnerPayload>());
    final message = payload as MailMessageInnerPayload;
    expect(message.messageSeq, 128);
    expect(message.recipientUserIds, ['user_b']);
    expect(message.toJson()['innerType'], 'message');
  });

  test('parses receipt, key check, key package, resend, and revoke payloads',
      () {
    expect(
      parser.parse({
        'innerType': 'receipt',
        'conversationId': 'conv',
        'receivedSeq': 1,
        'receivedEnvelopeHash': 'sha256:env',
        'receiverUserId': 'user_b',
        'receiverDeviceId': 'dev_b',
        'receivedAt': 1770000000000,
      }),
      isA<MailReceiptInnerPayload>(),
    );
    expect(
      parser.parse({
        'innerType': 'keyCrossCheck',
        'conversationId': 'conv',
        'keyPackageId': 'key_pkg',
        'keyPackageHash': 'sha256:key',
        'crossCheckChannel': 'secondary-email',
        'senderDeviceId': 'dev_a',
        'createdAt': 1770000000000,
      }),
      isA<MailKeyCrossCheckInnerPayload>(),
    );
    expect(
      parser.parse({
        'innerType': 'keyPackage',
        'conversationId': 'conv',
        'conversationEpoch': 3,
        'keyPackageId': 'key_pkg',
        'encryptedKeyEnvelope': 'encrypted',
        'recipientDeviceId': 'dev_b',
        'senderDeviceId': 'dev_a',
        'createdAt': 1770000000000,
      }),
      isA<MailKeyPackageInnerPayload>(),
    );
    expect(
      parser.parse({
        'innerType': 'resendRequest',
        'conversationId': 'conv',
        'missingSeq': [127, 129],
        'requesterDeviceId': 'dev_b',
        'createdAt': 1770000000000,
      }),
      isA<MailResendRequestInnerPayload>(),
    );
    expect(
      parser.parse({
        'innerType': 'revoke',
        'conversationId': 'conv',
        'targetSeq': 128,
        'reasonCode': 'sender_recalled',
        'createdAt': 1770000000000,
      }),
      isA<MailRevokeInnerPayload>(),
    );
  });

  test('builds normalized resend request inner payload', () {
    final payload = const MailInnerPayloadBuilder().buildResendRequest(
      conversationId: 'conv',
      missingSeq: [130, 127, 127, 129],
      requesterDeviceId: 'dev_b',
      createdAt: 1770000000000,
    );

    expect(payload.missingSeq, [127, 129, 130]);
    expect(payload.toJson()['innerType'], 'resendRequest');
  });

  test('MailInnerPayload extension converts to typed payload', () {
    final generic = MailInnerPayload.fromJson({
      'innerType': 'revoke',
      'conversationId': 'conv',
      'targetSeq': 128,
      'reasonCode': 'sender_recalled',
      'createdAt': 1770000000000,
    });

    expect(generic.toTyped(), isA<MailRevokeInnerPayload>());
  });
}
