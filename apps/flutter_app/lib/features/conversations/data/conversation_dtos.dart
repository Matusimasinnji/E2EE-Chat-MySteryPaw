class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.title,
    required this.createdByUserId,
    required this.updatedAt,
    this.avatarUrl,
    this.kind = 'direct',
    this.currentKeyVersion,
  });

  factory ConversationSummary.fromJson(Map<String, dynamic> json) {
    return ConversationSummary(
      id: json['id'].toString(),
      title: json['title']?.toString(),
      avatarUrl: json['avatarUrl']?.toString(),
      kind: json['kind']?.toString() ?? 'direct',
      currentKeyVersion: int.tryParse(json['currentKeyVersion'].toString()),
      createdByUserId: json['createdByUserId']?.toString(),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['updatedAt'].toString()) ?? 0,
      ),
    );
  }

  final String id;
  final String? title;
  final String? avatarUrl;
  final String kind;
  final int? currentKeyVersion;
  final String? createdByUserId;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'avatarUrl': avatarUrl,
        'kind': kind,
        'currentKeyVersion': currentKeyVersion,
        'createdByUserId': createdByUserId,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };
}

class UserSearchResult {
  const UserSearchResult({
    required this.id,
    required this.email,
    required this.displayName,
    this.contactCode,
    this.isGuest = false,
  });

  factory UserSearchResult.fromJson(Map<String, dynamic> json) {
    return UserSearchResult(
      id: json['id'].toString(),
      email: json['email']?.toString() ?? '',
      displayName: json['displayName'].toString(),
      contactCode: json['contactCode']?.toString(),
      isGuest: json['isGuest'] == true,
    );
  }

  final String id;
  final String email;
  final String displayName;
  final String? contactCode;
  final bool isGuest;
}

class ConversationMemberKeys {
  const ConversationMemberKeys({
    required this.userId,
    required this.displayName,
    required this.devices,
    this.email = '',
    this.contactCode,
    this.isGuest = false,
    this.role,
    this.tempAlias,
    this.joinedAt,
    this.removedAt,
    this.retainHistory = false,
  });

  factory ConversationMemberKeys.fromJson(Map<String, dynamic> json) {
    final devices = json['devices'];
    return ConversationMemberKeys(
      userId: json['userId'].toString(),
      email: json['email']?.toString() ?? '',
      displayName: json['displayName'].toString(),
      contactCode: json['contactCode']?.toString(),
      isGuest: json['isGuest'] == true,
      role: json['role']?.toString(),
      tempAlias: int.tryParse(json['tempAlias'].toString()),
      joinedAt: json['joinedAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              int.tryParse(json['joinedAt'].toString()) ?? 0,
            ),
      removedAt: json['removedAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              int.tryParse(json['removedAt'].toString()) ?? 0,
            ),
      retainHistory: json['retainHistory'] == true,
      devices: devices is List
          ? devices
              .whereType<Map<String, dynamic>>()
              .map(DevicePublicKeys.fromJson)
              .toList(growable: false)
          : const [],
    );
  }

  final String userId;
  final String email;
  final String displayName;
  final String? contactCode;
  final bool isGuest;
  final List<DevicePublicKeys> devices;
  final String? role;
  final int? tempAlias;
  final DateTime? joinedAt;
  final DateTime? removedAt;
  final bool retainHistory;
}

class TemporaryRoomResult {
  const TemporaryRoomResult({
    required this.conversation,
    required this.closesAt,
    this.roomCode,
    this.tempAlias,
  });

  factory TemporaryRoomResult.fromJson(Map<String, dynamic> json) {
    final conversation = json['conversation'];
    if (conversation is! Map<String, dynamic>) {
      throw const FormatException('Invalid temporary room response.');
    }
    return TemporaryRoomResult(
      conversation: ConversationSummary.fromJson(conversation),
      roomCode: json['roomCode']?.toString(),
      tempAlias: int.tryParse(json['tempAlias'].toString()) ??
          int.tryParse(conversation['tempAlias'].toString()),
      closesAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['closesAt'].toString()) ?? 0,
      ),
    );
  }

  final ConversationSummary conversation;
  final String? roomCode;
  final int? tempAlias;
  final DateTime closesAt;
}

class DevicePublicKeys {
  const DevicePublicKeys({
    required this.keyId,
    required this.deviceId,
    required this.identityPublicKey,
    required this.identityAlgorithm,
    required this.encryptionPublicKey,
    required this.encryptionAlgorithm,
    required this.publicFingerprint,
    this.keySignature,
    this.createdAt,
    this.isActive = true,
  });

  factory DevicePublicKeys.fromJson(Map<String, dynamic> json) {
    return DevicePublicKeys(
      keyId: json['keyId']?.toString() ?? '',
      deviceId: json['deviceId'].toString(),
      identityPublicKey: json['identityPublicKey'].toString(),
      identityAlgorithm: json['identityAlgorithm'].toString(),
      encryptionPublicKey: json['encryptionPublicKey'].toString(),
      encryptionAlgorithm: json['encryptionAlgorithm'].toString(),
      publicFingerprint: json['publicFingerprint']?.toString() ?? '',
      keySignature: json['keySignature']?.toString(),
      createdAt: int.tryParse(json['createdAt'].toString()),
      isActive: json['isActive'] != false,
    );
  }

  final String keyId;
  final String deviceId;
  final String identityPublicKey;
  final String identityAlgorithm;
  final String encryptionPublicKey;
  final String encryptionAlgorithm;
  final String publicFingerprint;
  final String? keySignature;
  final int? createdAt;
  final bool isActive;
}

class GroupKeyEnvelopeRequest {
  const GroupKeyEnvelopeRequest({
    required this.recipientUserId,
    required this.recipientDeviceId,
    required this.encryptedGroupKey,
    required this.algorithm,
    this.recipientKeyId,
  });

  final String recipientUserId;
  final String recipientDeviceId;
  final String? recipientKeyId;
  final String encryptedGroupKey;
  final String algorithm;

  Map<String, dynamic> toJson() => {
        'recipientUserId': recipientUserId,
        'recipientDeviceId': recipientDeviceId,
        if (recipientKeyId != null) 'recipientKeyId': recipientKeyId,
        'encryptedGroupKey': encryptedGroupKey,
        'algorithm': algorithm,
      };
}

class GroupKeyEnvelope {
  const GroupKeyEnvelope({
    required this.id,
    required this.conversationId,
    required this.keyVersion,
    required this.recipientUserId,
    required this.recipientDeviceId,
    required this.senderUserId,
    required this.encryptedGroupKey,
    required this.algorithm,
    required this.createdAt,
    this.recipientKeyId,
    this.senderDeviceId,
  });

  factory GroupKeyEnvelope.fromJson(Map<String, dynamic> json) {
    return GroupKeyEnvelope(
      id: json['id'].toString(),
      conversationId: json['conversationId'].toString(),
      keyVersion: int.tryParse(json['keyVersion'].toString()) ?? 0,
      recipientUserId: json['recipientUserId'].toString(),
      recipientDeviceId: json['recipientDeviceId'].toString(),
      recipientKeyId: json['recipientKeyId']?.toString(),
      senderUserId: json['senderUserId'].toString(),
      senderDeviceId: json['senderDeviceId']?.toString(),
      encryptedGroupKey: json['encryptedGroupKey'].toString(),
      algorithm: json['algorithm'].toString(),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['createdAt'].toString()) ?? 0,
      ),
    );
  }

  final String id;
  final String conversationId;
  final int keyVersion;
  final String recipientUserId;
  final String recipientDeviceId;
  final String? recipientKeyId;
  final String senderUserId;
  final String? senderDeviceId;
  final String encryptedGroupKey;
  final String algorithm;
  final DateTime createdAt;
}

class CiphertextMessage {
  const CiphertextMessage({
    required this.id,
    required this.conversationId,
    required this.senderUserId,
    required this.senderDeviceId,
    required this.ciphertext,
    required this.nonce,
    required this.headerJson,
    required this.createdAt,
    this.keyVersion,
    this.deletedAt,
  });

  factory CiphertextMessage.fromJson(Map<String, dynamic> json) {
    return CiphertextMessage(
      id: json['id'].toString(),
      conversationId: json['conversationId'].toString(),
      senderUserId: json['senderUserId'].toString(),
      senderDeviceId: json['senderDeviceId'].toString(),
      ciphertext: json['ciphertext'].toString(),
      nonce: json['nonce'].toString(),
      headerJson: json['headerJson'].toString(),
      keyVersion: int.tryParse(json['keyVersion'].toString()),
      deletedAt: json['deletedAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              int.tryParse(json['deletedAt'].toString()) ?? 0,
            ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['createdAt'].toString()) ?? 0,
      ),
    );
  }

  final String id;
  final String conversationId;
  final String senderUserId;
  final String senderDeviceId;
  final String ciphertext;
  final String nonce;
  final String headerJson;
  final int? keyVersion;
  final DateTime createdAt;
  final DateTime? deletedAt;

  bool get isRecalled => deletedAt != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'conversationId': conversationId,
        'senderUserId': senderUserId,
        'senderDeviceId': senderDeviceId,
        'ciphertext': ciphertext,
        'nonce': nonce,
        'headerJson': headerJson,
        'keyVersion': keyVersion,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'deletedAt': deletedAt?.millisecondsSinceEpoch,
      };
}

class ConversationEvent {
  const ConversationEvent({
    required this.id,
    required this.conversationId,
    required this.eventType,
    required this.createdAt,
    this.actorUserId,
    this.targetUserId,
    this.keyVersion,
  });

  factory ConversationEvent.fromJson(Map<String, dynamic> json) {
    return ConversationEvent(
      id: json['id'].toString(),
      conversationId: json['conversationId'].toString(),
      actorUserId: json['actorUserId']?.toString(),
      eventType: json['eventType'].toString(),
      targetUserId: json['targetUserId']?.toString(),
      keyVersion: int.tryParse(json['keyVersion'].toString()),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['createdAt'].toString()) ?? 0,
      ),
    );
  }

  final String id;
  final String conversationId;
  final String? actorUserId;
  final String eventType;
  final String? targetUserId;
  final int? keyVersion;
  final DateTime createdAt;
}

class SyncPayload {
  const SyncPayload({
    required this.serverTime,
    required this.conversations,
    required this.messages,
    required this.hasMore,
    this.nextCursor = const {},
    this.events = const [],
  });

  factory SyncPayload.fromJson(Map<String, dynamic> json) {
    final conversations = json['conversations'];
    final messages = json['messages'];
    final events = json['events'];
    final nextCursor = json['nextCursor'];
    return SyncPayload(
      serverTime: int.tryParse(json['serverTime'].toString()) ?? 0,
      conversations: conversations is List
          ? conversations
              .whereType<Map<String, dynamic>>()
              .map(ConversationSummary.fromJson)
              .toList(growable: false)
          : const [],
      messages: messages is List
          ? messages
              .whereType<Map<String, dynamic>>()
              .map(CiphertextMessage.fromJson)
              .toList(growable: false)
          : const [],
      events: events is List
          ? events
              .whereType<Map<String, dynamic>>()
              .map(ConversationEvent.fromJson)
              .toList(growable: false)
          : const [],
      hasMore: json['hasMore'] == true,
      nextCursor: nextCursor is Map
          ? nextCursor.map(
              (key, value) => MapEntry(
                key.toString(),
                int.tryParse(value.toString()) ?? 0,
              ),
            )
          : const {},
    );
  }

  final int serverTime;
  final List<ConversationSummary> conversations;
  final List<CiphertextMessage> messages;
  final List<ConversationEvent> events;
  final bool hasMore;
  final Map<String, int> nextCursor;
}
