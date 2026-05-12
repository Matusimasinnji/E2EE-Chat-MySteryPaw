class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.title,
    required this.createdByUserId,
    required this.updatedAt,
  });

  factory ConversationSummary.fromJson(Map<String, dynamic> json) {
    return ConversationSummary(
      id: json['id'].toString(),
      title: json['title']?.toString(),
      createdByUserId: json['createdByUserId']?.toString(),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['updatedAt'].toString()) ?? 0,
      ),
    );
  }

  final String id;
  final String? title;
  final String? createdByUserId;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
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
      email: json['email'].toString(),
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
  });

  factory ConversationMemberKeys.fromJson(Map<String, dynamic> json) {
    final devices = json['devices'];
    return ConversationMemberKeys(
      userId: json['userId'].toString(),
      displayName: json['displayName'].toString(),
      devices: devices is List
          ? devices
              .whereType<Map<String, dynamic>>()
              .map(DevicePublicKeys.fromJson)
              .toList(growable: false)
          : const [],
    );
  }

  final String userId;
  final String displayName;
  final List<DevicePublicKeys> devices;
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
  final bool isActive;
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
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'conversationId': conversationId,
        'senderUserId': senderUserId,
        'senderDeviceId': senderDeviceId,
        'ciphertext': ciphertext,
        'nonce': nonce,
        'headerJson': headerJson,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };
}

class SyncPayload {
  const SyncPayload({
    required this.serverTime,
    required this.conversations,
    required this.messages,
    required this.hasMore,
  });

  factory SyncPayload.fromJson(Map<String, dynamic> json) {
    final conversations = json['conversations'];
    final messages = json['messages'];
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
      hasMore: json['hasMore'] == true,
    );
  }

  final int serverTime;
  final List<ConversationSummary> conversations;
  final List<CiphertextMessage> messages;
  final bool hasMore;
}
