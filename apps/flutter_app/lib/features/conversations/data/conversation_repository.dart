import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/dio_factory.dart';
import '../../../security/crypto_models.dart';
import 'conversation_dtos.dart';

final conversationRepositoryProvider = Provider<ConversationRepository>((ref) {
  return ConversationRepository(apiClient: ref.watch(apiClientProvider));
});

class ConversationRepository {
  const ConversationRepository({required ApiClient apiClient})
      : _apiClient = apiClient;

  final ApiClient _apiClient;

  Future<List<UserSearchResult>> searchUsersByEmail(String email) async {
    final query = Uri(queryParameters: {
      'email': email.trim(),
      'limit': '5',
    }).query;
    final response = await _apiClient.getJson('/users/search?$query');
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法搜索用户');
    }

    final users = response.data?['users'];
    if (users is! List) {
      return const [];
    }

    return users
        .whereType<Map<String, dynamic>>()
        .map(UserSearchResult.fromJson)
        .toList(growable: false);
  }

  Future<UserSearchResult> resolveUser({
    required String kind,
    required String value,
  }) async {
    final query = Uri(queryParameters: {
      'kind': kind,
      'value': value.trim(),
    }).query;
    final response = await _apiClient.getJson('/users/resolve?$query');
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法查找联系人');
    }

    final user = response.data?['user'];
    if (user is! Map<String, dynamic>) {
      throw const AppError('服务器响应格式错误');
    }
    return UserSearchResult.fromJson(user);
  }

  Future<ConversationSummary> createOneToOneConversation(
      UserSearchResult user) async {
    final response = await _apiClient.postJson(
      '/conversations',
      body: {
        'title': user.displayName,
        'memberUserIds': [user.id],
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法创建会话');
    }

    final conversation = response.data?['conversation'];
    if (conversation is! Map<String, dynamic>) {
      throw const AppError('服务器响应格式错误');
    }

    return ConversationSummary.fromJson(conversation);
  }

  Future<List<ConversationSummary>> listConversations() async {
    final response = await _apiClient.getJson('/conversations');
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法加载会话');
    }

    final conversations = response.data?['conversations'];
    if (conversations is! List) {
      return const [];
    }

    return conversations
        .whereType<Map<String, dynamic>>()
        .map(ConversationSummary.fromJson)
        .toList(growable: false);
  }

  Future<List<CiphertextMessage>> listMessages(String conversationId) async {
    final response = await _apiClient.getJson('/messages/$conversationId');
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法加载消息');
    }

    final messages = response.data?['messages'];
    if (messages is! List) {
      return const [];
    }

    final byId = <String, CiphertextMessage>{};
    for (final message in messages
        .whereType<Map<String, dynamic>>()
        .map(CiphertextMessage.fromJson)) {
      byId[message.id] = message;
    }

    return byId.values.toList(growable: false);
  }

  Future<List<ConversationMemberKeys>> listMemberKeys(
      String conversationId) async {
    final response =
        await _apiClient.getJson('/conversations/$conversationId/member-keys');
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法加载成员设备密钥');
    }

    final members = response.data?['members'];
    if (members is! List) {
      return const [];
    }

    return members
        .whereType<Map<String, dynamic>>()
        .map(ConversationMemberKeys.fromJson)
        .toList(growable: false);
  }

  Future<SyncPayload> sync({int? since}) async {
    final query = Uri(
      queryParameters: {
        if (since != null) 'since': since.toString(),
      },
    ).query;
    final response =
        await _apiClient.getJson(query.isEmpty ? '/sync' : '/sync?$query');
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法同步消息');
    }
    return SyncPayload.fromJson(response.data ?? const {});
  }

  Future<CiphertextMessage> sendEncryptedMessage({
    required String conversationId,
    required String senderDeviceId,
    required EncryptedMessage encryptedMessage,
  }) async {
    final response = await _apiClient.postJson(
      '/messages',
      body: {
        'conversationId': conversationId,
        'clientMessageId': 'client_${DateTime.now().microsecondsSinceEpoch}',
        'senderDeviceId': senderDeviceId,
        'ciphertext': encryptedMessage.ciphertext,
        'nonce': encryptedMessage.nonce,
        'headerJson': encryptedMessage.headerJson,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法发送加密消息');
    }

    final message = response.data?['message'];
    if (message is! Map<String, dynamic>) {
      throw const AppError('服务器响应格式错误');
    }

    return CiphertextMessage.fromJson(message);
  }

  Future<CiphertextMessage> sendDevelopmentPlaceholderMessage({
    required String conversationId,
    required String senderDeviceId,
    required String draftText,
  }) async {
    if (draftText.trim().isEmpty) {
      throw const AppError('请输入消息');
    }

    final nonce = _randomBase64Url(16);
    final response = await _apiClient.postJson(
      '/messages',
      body: {
        'conversationId': conversationId,
        'clientMessageId': 'client_${DateTime.now().microsecondsSinceEpoch}',
        'senderDeviceId': senderDeviceId,
        'ciphertext': 'dev-placeholder-message-v1:$nonce',
        'nonce': nonce,
        'headerJson': jsonEncode({
          'kind': 'development-placeholder',
          'bodyStoredByServer': false,
        }),
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法发送占位消息');
    }

    final message = response.data?['message'];
    if (message is! Map<String, dynamic>) {
      throw const AppError('服务器响应格式错误');
    }

    return CiphertextMessage.fromJson(message);
  }

  String _randomBase64Url(int byteLength) {
    final random = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
