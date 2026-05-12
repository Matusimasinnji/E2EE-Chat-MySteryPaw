import 'package:flutter/material.dart';
import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_app/features/conversations/presentation/widgets/message_bubble.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('placeholder message displays development placeholder text',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            message: CiphertextMessage(
              id: 'msg_1',
              conversationId: 'conv_1',
              senderUserId: 'alice_user',
              senderDeviceId: 'alice_device',
              ciphertext: 'dev-placeholder-message-v1',
              nonce: 'nonce',
              headerJson: '{"kind":"development-placeholder"}',
              createdAt: DateTime.fromMillisecondsSinceEpoch(1),
            ),
            text: '开发占位密文消息',
            isMine: false,
            placeholder: true,
          ),
        ),
      ),
    );

    expect(find.text('开发占位密文消息'), findsOneWidget);
  });
}
