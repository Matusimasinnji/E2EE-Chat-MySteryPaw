import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/dio_factory.dart';
import '../../../core/network/service_connectivity.dart';
import '../../../core/auth/session_controller.dart';
import '../../../security/crypto_models.dart';
import '../../../security/identity_key_manager.dart';
import 'conversation_cache_repository.dart';
import 'conversation_dtos.dart';

final conversationRepositoryProvider = Provider<ConversationRepository>((ref) {
  return ConversationRepository(
    apiClient: ref.watch(apiClientProvider),
    cache: ref.watch(conversationCacheRepositoryProvider),
    userId: ref.watch(sessionControllerProvider).user?.id,
    connectivity: ref.read(serviceConnectivityProvider.notifier),
  );
});

class ConversationRepository {
  ConversationRepository({
    required ApiClient apiClient,
    required ConversationCacheRepository cache,
    required String? userId,
    required ServiceConnectivityController connectivity,
    IdentityKeyManager? identityKeyManager,
  })  : _apiClient = apiClient,
        _cache = cache,
        _userId = userId,
        _connectivity = connectivity,
        _identityKeyManager = identityKeyManager ?? IdentityKeyManager();

  final ApiClient _apiClient;
  final ConversationCacheRepository _cache;
  final String? _userId;
  final ServiceConnectivityController _connectivity;
  final IdentityKeyManager _identityKeyManager;

  Future<List<UserSearchResult>> searchUsersByEmail(String email) async {
    final query = Uri(queryParameters: {
      'contactCode': email.trim().toUpperCase(),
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

  Future<ConversationSummary> createGroupConversation({
    required String title,
    required List<String> memberUserIds,
  }) async {
    final response = await _apiClient.postJson(
      '/conversations',
      body: {
        'kind': 'group',
        'title': title,
        'memberUserIds': memberUserIds,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to create group conversation.');
    }

    final conversation = response.data?['conversation'];
    if (conversation is! Map<String, dynamic>) {
      throw const AppError('Invalid server response.');
    }

    return ConversationSummary.fromJson(conversation);
  }

  Future<TemporaryRoomResult> createTemporaryRoom({
    String? title,
    int? maxMembers,
  }) async {
    final response = await _apiClient.postJson(
      '/conversations/temporary-rooms',
      body: {
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
        if (maxMembers != null) 'maxMembers': maxMembers,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to create temporary room.');
    }
    return TemporaryRoomResult.fromJson(response.data ?? const {});
  }

  Future<TemporaryRoomResult> joinTemporaryRoom(String roomCode) async {
    final response = await _apiClient.postJson(
      '/conversations/temporary-rooms/join',
      body: {'roomCode': roomCode.trim()},
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to join temporary room.');
    }
    return TemporaryRoomResult.fromJson(response.data ?? const {});
  }

  Future<ConversationSummary> updateConversationTitle({
    required String conversationId,
    required String title,
  }) async {
    final response = await _apiClient.patchJson(
      '/conversations/$conversationId',
      body: {'title': title.trim()},
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to update group name.');
    }
    final conversation = response.data?['conversation'];
    if (conversation is! Map<String, dynamic>) {
      throw const AppError('Invalid server response.');
    }
    return ConversationSummary.fromJson(conversation);
  }

  Future<ConversationSummary> getConversation(String conversationId) async {
    final response = await _apiClient.getJson('/conversations/$conversationId');
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to load conversation.');
    }

    final conversation = response.data?['conversation'];
    if (conversation is! Map<String, dynamic>) {
      throw const AppError('Invalid server response.');
    }
    return ConversationSummary.fromJson(conversation);
  }

  Future<List<ConversationSummary>> listConversations() async {
    try {
      final response = await _apiClient.getJson('/conversations');
      if (!response.ok) {
        throw response.error?.toAppError() ?? const AppError('无法加载会话');
      }

      final conversations = response.data?['conversations'];
      if (conversations is! List) {
        _connectivity.markOnline();
        return const [];
      }

      final items = conversations
          .whereType<Map<String, dynamic>>()
          .map(ConversationSummary.fromJson)
          .toList(growable: false);
      final userId = _userId;
      if (userId != null) {
        await _cache.writeConversations(userId, items);
      }
      _connectivity.markOnline();
      return userId == null ? items : await _cache.readConversations(userId);
    } on AppError catch (error) {
      _connectivity.markOffline(error.message);
      final userId = _userId;
      if (userId != null) {
        final cached = await _cache.readConversations(userId);
        if (cached.isNotEmpty) return cached;
      }
      rethrow;
    }
  }

  Future<({List<CiphertextMessage> messages, bool hasMore})> listMessages(
    String conversationId, {
    int? before,
  }) async {
    try {
      final queryParams = <String, String>{
        if (before != null) 'cursor': before.toString(),
      };
      final query = Uri(queryParameters: queryParams).query;
      final path = query.isEmpty
          ? '/messages/$conversationId'
          : '/messages/$conversationId?$query';
      final response = await _apiClient.getJson(path);
      if (!response.ok) {
        throw response.error?.toAppError() ?? const AppError('无法加载消息');
      }

      final messages = response.data?['messages'];
      if (messages is! List) {
        _connectivity.markOnline();
        return (messages: const <CiphertextMessage>[], hasMore: false);
      }

      final byId = <String, CiphertextMessage>{};
      for (final message in messages
          .whereType<Map<String, dynamic>>()
          .map(CiphertextMessage.fromJson)) {
        byId[message.id] = message;
      }

      final items = byId.values.toList(growable: false)
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final userId = _userId;
      if (userId != null && before == null) {
        await _cache.writeMessages(userId, conversationId, items);
      }
      _connectivity.markOnline();
      final hasMore = response.data?['hasMore'] == true;
      return (messages: items, hasMore: hasMore);
    } on AppError catch (error) {
      _connectivity.markOffline(error.message);
      final userId = _userId;
      if (userId != null) {
        final cached = await _cache.readMessages(userId, conversationId);
        if (cached.isNotEmpty) return (messages: cached, hasMore: false);
      }
      rethrow;
    }
  }

  Future<List<ConversationMemberKeys>> listMemberKeys(
    String conversationId, {
    bool verifySignatures = true,
  }) async {
    final response =
        await _apiClient.getJson('/conversations/$conversationId/member-keys');
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to load member device keys.');
    }

    final members = response.data?['members'];
    if (members is! List) {
      return const [];
    }

    final parsed = members
        .whereType<Map<String, dynamic>>()
        .map(ConversationMemberKeys.fromJson)
        .toList(growable: false);
    if (!verifySignatures) {
      return parsed;
    }
    final verified = <ConversationMemberKeys>[];
    for (final member in parsed) {
      final devices = <DevicePublicKeys>[];
      for (final device in member.devices) {
        final keySignature = device.keySignature;
        final createdAt = device.createdAt;
        if (keySignature == null || createdAt == null) {
          continue;
        }
        final ok = await _identityKeyManager.verifyDeviceKeySignature(
          keyId: device.keyId,
          deviceId: device.deviceId,
          identityPublicKey: device.identityPublicKey,
          encryptionPublicKey: device.encryptionPublicKey,
          identityAlgorithm: device.identityAlgorithm,
          encryptionAlgorithm: device.encryptionAlgorithm,
          createdAt: createdAt,
          keySignature: keySignature,
          publicFingerprint: device.publicFingerprint,
        );
        if (ok) {
          devices.add(device);
        }
      }
      verified.add(ConversationMemberKeys(
        userId: member.userId,
        email: member.email,
        displayName: member.displayName,
        contactCode: member.contactCode,
        isGuest: member.isGuest,
        devices: devices,
        role: member.role,
        tempAlias: member.tempAlias,
        joinedAt: member.joinedAt,
        removedAt: member.removedAt,
        retainHistory: member.retainHistory,
      ));
    }
    return verified;
  }

  Future<List<DevicePublicKeys>> listPublicDeviceKeysForUser(
      String userId) async {
    final response =
        await _apiClient.getJson('/users/$userId/device-keys/public');
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to load public device keys.');
    }
    final keys = response.data?['deviceKeys'];
    if (keys is! List) return const [];
    return keys
        .whereType<Map<String, dynamic>>()
        .map(DevicePublicKeys.fromJson)
        .toList(growable: false);
  }

  Future<List<ConversationMemberKeys>> listConversationMembers(
      String conversationId) async {
    final response =
        await _apiClient.getJson('/conversations/$conversationId/members');
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to load group members.');
    }
    final members = response.data?['members'];
    if (members is! List) return const [];
    return members
        .whereType<Map<String, dynamic>>()
        .map(ConversationMemberKeys.fromJson)
        .toList(growable: false);
  }

  Future<List<GroupKeyEnvelope>> listGroupKeyEnvelopes({
    required String conversationId,
    String? recipientDeviceId,
    int? sinceVersion,
  }) async {
    final query = Uri(
      queryParameters: {
        if (recipientDeviceId != null) 'recipientDeviceId': recipientDeviceId,
        if (sinceVersion != null) 'sinceVersion': sinceVersion.toString(),
      },
    ).query;
    final response = await _apiClient.getJson(
      query.isEmpty
          ? '/conversations/$conversationId/key-envelopes'
          : '/conversations/$conversationId/key-envelopes?$query',
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to load group key envelopes.');
    }

    final envelopes = response.data?['keyEnvelopes'];
    if (envelopes is! List) return const [];
    return envelopes
        .whereType<Map<String, dynamic>>()
        .map(GroupKeyEnvelope.fromJson)
        .toList(growable: false);
  }

  Future<void> createGroupKeyVersion({
    required String conversationId,
    required int keyVersion,
    required String senderDeviceId,
    required String reason,
    required List<GroupKeyEnvelopeRequest> keyEnvelopes,
  }) async {
    final response = await _apiClient.postJson(
      '/conversations/$conversationId/key-versions',
      body: {
        'keyVersion': keyVersion,
        'senderDeviceId': senderDeviceId,
        'reason': reason,
        'keyEnvelopes':
            keyEnvelopes.map((envelope) => envelope.toJson()).toList(),
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to distribute group key.');
    }
  }

  Future<void> addGroupMember({
    required String conversationId,
    required String memberUserId,
    required int keyVersion,
    required List<GroupKeyEnvelopeRequest> keyEnvelopes,
  }) async {
    final response = await _apiClient.postJson(
      '/conversations/$conversationId/members',
      body: {
        'memberUserId': memberUserId,
        'keyVersion': keyVersion,
        'keyEnvelopes':
            keyEnvelopes.map((envelope) => envelope.toJson()).toList(),
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to add group member.');
    }
  }

  Future<void> removeGroupMember({
    required String conversationId,
    required String memberUserId,
    required int keyVersion,
    required List<GroupKeyEnvelopeRequest> keyEnvelopes,
    bool keepHistory = false,
  }) async {
    final response = await _apiClient.deleteJson(
      '/conversations/$conversationId/members/$memberUserId',
      body: {
        'keyVersion': keyVersion,
        'keyEnvelopes':
            keyEnvelopes.map((envelope) => envelope.toJson()).toList(),
        if (keepHistory) 'keepHistory': true,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to remove group member.');
    }
  }

  Future<void> transferGroupOwner({
    required String conversationId,
    required String newOwnerUserId,
    required int keyVersion,
    required List<GroupKeyEnvelopeRequest> keyEnvelopes,
  }) async {
    final response = await _apiClient.postJson(
      '/conversations/$conversationId/owner',
      body: {
        'newOwnerUserId': newOwnerUserId,
        'keyVersion': keyVersion,
        'keyEnvelopes':
            keyEnvelopes.map((envelope) => envelope.toJson()).toList(),
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to transfer group owner.');
    }
  }

  Future<void> dissolveConversation(String conversationId) async {
    final response =
        await _apiClient.deleteJson('/conversations/$conversationId');
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to dissolve conversation.');
    }
  }

  Future<List<ConversationEvent>> listConversationEvents(
      String conversationId) async {
    final response =
        await _apiClient.getJson('/conversations/$conversationId/events');
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to load group events.');
    }
    final events = response.data?['events'];
    if (events is! List) return const [];
    final items = events
        .whereType<Map<String, dynamic>>()
        .map(ConversationEvent.fromJson)
        .toList(growable: false)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return items;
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
      throw response.error?.toAppError() ??
          const AppError('Unable to sync messages.');
    }
    final payload = SyncPayload.fromJson(response.data ?? const {});
    final userId = _userId;
    if (userId != null) {
      if (payload.conversations.isNotEmpty) {
        final existing = await _cache.readConversations(userId);
        final byId = {for (final item in existing) item.id: item};
        for (final item in payload.conversations) {
          byId[item.id] = item;
        }
        await _cache.writeConversations(userId, byId.values.toList());
      }
      final messagesByConversation = <String, List<CiphertextMessage>>{};
      for (final message in payload.messages) {
        messagesByConversation
            .putIfAbsent(message.conversationId, () => <CiphertextMessage>[])
            .add(message);
      }
      for (final entry in messagesByConversation.entries) {
        final existing = await _cache.readMessages(userId, entry.key);
        final byId = {for (final item in existing) item.id: item};
        for (final item in entry.value) {
          byId[item.id] = item;
        }
        final merged = byId.values.toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        await _cache.writeMessages(userId, entry.key, merged);
      }
    }
    return payload;
  }

  Future<CiphertextMessage> sendEncryptedMessage({
    required String conversationId,
    required String senderDeviceId,
    required EncryptedMessage encryptedMessage,
    String? clientMessageId,
    int? keyVersion,
  }) async {
    final outgoingClientMessageId =
        clientMessageId ?? 'client_${DateTime.now().microsecondsSinceEpoch}';
    final response = await _apiClient.postJson(
      '/messages',
      body: {
        'conversationId': conversationId,
        'clientMessageId': outgoingClientMessageId,
        'senderDeviceId': senderDeviceId,
        'ciphertext': encryptedMessage.ciphertext,
        'nonce': encryptedMessage.nonce,
        'headerJson': encryptedMessage.headerJson,
        if (keyVersion != null) 'keyVersion': keyVersion,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to send encrypted message.');
    }

    final message = response.data?['message'];
    if (message is! Map<String, dynamic>) {
      throw const AppError('Invalid server response.');
    }
    final sent = CiphertextMessage.fromJson(message);
    final userId = _userId;
    if (userId != null) {
      final cached = await _cache.readMessages(userId, conversationId);
      await _cache.writeMessages(userId, conversationId, [...cached, sent]);
    }
    _connectivity.markOnline();
    return sent;
  }

  Future<CiphertextMessage> recallMessage(String messageId) async {
    final response = await _apiClient.deleteJson('/messages/$messageId');
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法撤回消息');
    }
    final message = response.data?['message'];
    if (message is! Map<String, dynamic>) {
      throw const AppError('服务端响应格式错误');
    }
    final recalled = CiphertextMessage.fromJson(message);
    final userId = _userId;
    if (userId != null) {
      final cached = await _cache.readMessages(userId, recalled.conversationId);
      await _cache.writeMessages(
        userId,
        recalled.conversationId,
        [
          for (final item in cached)
            if (item.id == recalled.id) recalled else item,
        ],
      );
      await _cache.removePlaintext(
          userId, recalled.conversationId, recalled.id);
    }
    return recalled;
  }

  Future<CiphertextMessage> sendDevelopmentPlaceholderMessage({
    required String conversationId,
    required String senderDeviceId,
    required String draftText,
    int? keyVersion,
  }) async {
    if (kReleaseMode) {
      throw const AppError(
          'Development placeholder messages are disabled in release builds.');
    }
    if (draftText.trim().isEmpty) {
      throw const AppError('Message cannot be empty.');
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
        if (keyVersion != null) 'keyVersion': keyVersion,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to send placeholder message.');
    }

    final message = response.data?['message'];
    if (message is! Map<String, dynamic>) {
      throw const AppError('Invalid server response.');
    }

    return CiphertextMessage.fromJson(message);
  }

  String _randomBase64Url(int byteLength) {
    final random = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Future<bool> getAllowRetainHistoryOnLeave(String conversationId) async {
    final response = await _apiClient.getJson(
      '/conversations/$conversationId/settings',
    );
    if (!response.ok) {
      return false;
    }
    return response.data?['allowRetainHistoryOnLeave'] == true;
  }

  Future<void> setAllowRetainHistoryOnLeave(
    String conversationId,
    bool allow,
  ) async {
    final response = await _apiClient.patchJson(
      '/conversations/$conversationId/settings',
      body: {'allowRetainHistoryOnLeave': allow},
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to update conversation settings.');
    }
  }

  Future<bool> getScreenshotProtectionEnabled(String conversationId) async {
    final data = await getConversationSettings(conversationId);
    return data['screenshotProtectionEnabled'] == true;
  }

  Future<ScreenshotProtectionUpdateResult> setScreenshotProtectionEnabled(
    String conversationId,
    bool enabled, {
    bool approveDisable = false,
  }) async {
    final response = await _apiClient.patchJson(
      '/conversations/$conversationId/settings',
      body: {
        'screenshotProtectionEnabled': enabled,
        if (approveDisable) 'approveDisableScreenshotProtection': true,
      },
    );
    if (!response.ok) {
      if (!enabled &&
          (response.error?.code == 'SCREENSHOT_DISABLE_APPROVAL_REQUIRED' ||
              response.error?.code == 'SCREENSHOT_DISABLE_APPROVAL_PENDING')) {
        return ScreenshotProtectionUpdateResult.disableRequestPending;
      }
      throw response.error?.toAppError() ??
          const AppError('Unable to update screenshot protection setting.');
    }
    return ScreenshotProtectionUpdateResult.updated;
  }

  Future<void> rejectDisableScreenshotProtection(String conversationId) async {
    final response = await _apiClient.patchJson(
      '/conversations/$conversationId/settings',
      body: {'rejectDisableScreenshotProtection': true},
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError(
            'Unable to reject disable screenshot protection request.',
          );
    }
  }

  Future<void> notifyScreenshotEvent(String conversationId) async {
    final response = await _apiClient.postJson(
      '/conversations/$conversationId/screenshot-notification',
      body: {'timestamp': DateTime.now().toIso8601String()},
    );
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to notify screenshot event.');
    }
  }

  Future<Map<String, dynamic>> getConversationSettings(
    String conversationId,
  ) async {
    final response =
        await _apiClient.getJson('/conversations/$conversationId/settings');
    if (!response.ok) {
      throw response.error?.toAppError() ??
          const AppError('Unable to load conversation settings.');
    }
    return response.data ?? const <String, dynamic>{};
  }
}

enum ScreenshotProtectionUpdateResult {
  updated,
  disableRequestPending,
}
