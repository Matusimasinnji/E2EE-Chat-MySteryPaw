import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/core/network/api_client.dart';
import 'package:flutter_app/core/network/api_response.dart';
import 'package:flutter_app/features/auth/data/auth_dtos.dart';
import 'package:flutter_app/features/auth/data/auth_repository.dart';
import 'package:flutter_app/security/crypto_adapter.dart';

class FakeApiClient implements ApiClient {
  FakeApiClient(this.response);

  final ApiEnvelope<Map<String, dynamic>> response;

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> getJson(String path) async {
    return response;
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> postJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return response;
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> patchJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return response;
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> deleteJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return response;
  }
}

void main() {
  test('AuthRepository handles successful response', () async {
    final repository = AuthRepository(
      apiClient: FakeApiClient(
        const ApiEnvelope.success({
          'user': {
            'id': 'user_1',
            'email': 'user@example.com',
            'displayName': 'User',
          },
        }),
      ),
    );

    final user = await repository.login(
      const LoginRequestDto(
          email: 'user@example.com', password: 'password-123'),
    );

    expect(user.id, 'user_1');
  });

  test('AuthRepository handles error response', () async {
    final repository = AuthRepository(
      apiClient: FakeApiClient(
        const ApiEnvelope.failure(
          ApiError(
            code: 'INVALID_CREDENTIALS',
            message: 'Invalid email or password.',
            requestId: 'req_1',
          ),
        ),
      ),
    );

    expect(
      repository.login(
        const LoginRequestDto(
            email: 'user@example.com', password: 'password-123'),
      ),
      throwsException,
    );
  });

  test('CryptoAdapter encrypts and decrypts local development payloads',
      () async {
    const adapter = CryptoAdapter();
    final identity = await adapter.generateIdentityKeyPair();

    final encryptedMessage = await adapter.encryptMessage(
      plaintext: 'secret message',
      conversationId: 'conv_1',
      senderDeviceId: 'device_1',
      recipientPublicKeys: [identity.publicKey],
    );
    final decryptedMessage = await adapter.decryptMessage(
      encryptedMessage: encryptedMessage,
      conversationId: 'conv_1',
    );
    expect(utf8.decode(decryptedMessage), 'secret message');

    final attachmentBytes = Uint8List.fromList(utf8.encode('secret file'));
    final encryptedAttachment = await adapter.encryptAttachment(
      plaintext: attachmentBytes,
      conversationId: 'conv_1',
    );
    final decryptedAttachment = await adapter.decryptAttachment(
      encryptedAttachment: encryptedAttachment,
      conversationId: 'conv_1',
    );
    expect(decryptedAttachment, attachmentBytes);
    await expectLater(
      adapter.decryptMessage(
        encryptedMessage: encryptedMessage,
        conversationId: 'conv_2',
      ),
      throwsStateError,
    );
  });
}
