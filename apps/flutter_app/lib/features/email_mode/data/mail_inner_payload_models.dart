import 'mail_package_models.dart';

extension MailInnerPayloadTypedX on MailInnerPayload {
  MailTypedInnerPayload toTyped() {
    return const MailInnerPayloadParser().parse(
      Map<String, dynamic>.from(values),
    );
  }
}

abstract class MailTypedInnerPayload {
  const MailTypedInnerPayload();

  MailInnerPayloadType get type;

  Map<String, Object?> toJson();
}

class MailMessageInnerPayload extends MailTypedInnerPayload {
  const MailMessageInnerPayload({
    required this.conversationId,
    required this.conversationEpoch,
    required this.messageSeq,
    required this.previousEnvelopeHash,
    required this.senderUserId,
    required this.senderDeviceId,
    required this.recipientUserIds,
    required this.keyVersion,
    required this.message,
    required this.antiReplay,
    this.receiptPolicy,
  });

  final String conversationId;
  final int conversationEpoch;
  final int messageSeq;
  final String previousEnvelopeHash;
  final String senderUserId;
  final String senderDeviceId;
  final List<String> recipientUserIds;
  final int keyVersion;
  final Map<String, Object?> message;
  final Map<String, Object?> antiReplay;
  final Map<String, Object?>? receiptPolicy;

  @override
  MailInnerPayloadType get type => MailInnerPayloadType.message;

  factory MailMessageInnerPayload.fromJson(Map<String, dynamic> json) {
    return MailMessageInnerPayload(
      conversationId: _string(json, 'conversationId'),
      conversationEpoch: _int(json, 'conversationEpoch'),
      messageSeq: _int(json, 'messageSeq'),
      previousEnvelopeHash: _string(json, 'previousEnvelopeHash'),
      senderUserId: _string(json, 'senderUserId'),
      senderDeviceId: _string(json, 'senderDeviceId'),
      recipientUserIds: _stringList(json, 'recipientUserIds'),
      keyVersion: _int(json, 'keyVersion'),
      message: _map(json, 'message'),
      antiReplay: _map(json, 'antiReplay'),
      receiptPolicy:
          json['receiptPolicy'] == null ? null : _map(json, 'receiptPolicy'),
    );
  }

  String get messageId => message['messageId']?.toString() ?? '';
  int get createdAt => int.tryParse(antiReplay['createdAt'].toString()) ?? 0;
  String get plaintextBody => message['body']?.toString() ?? '';

  @override
  Map<String, Object?> toJson() => {
        'innerType': type.name,
        'conversationId': conversationId,
        'conversationEpoch': conversationEpoch,
        'messageSeq': messageSeq,
        'previousEnvelopeHash': previousEnvelopeHash,
        'senderUserId': senderUserId,
        'senderDeviceId': senderDeviceId,
        'recipientUserIds': recipientUserIds,
        'keyVersion': keyVersion,
        'message': message,
        if (receiptPolicy != null) 'receiptPolicy': receiptPolicy,
        'antiReplay': antiReplay,
      };
}

class MailReceiptInnerPayload extends MailTypedInnerPayload {
  const MailReceiptInnerPayload({
    required this.conversationId,
    required this.receivedSeq,
    required this.receivedEnvelopeHash,
    required this.receiverUserId,
    required this.receiverDeviceId,
    required this.receivedAt,
  });

  final String conversationId;
  final int receivedSeq;
  final String receivedEnvelopeHash;
  final String receiverUserId;
  final String receiverDeviceId;
  final int receivedAt;

  @override
  MailInnerPayloadType get type => MailInnerPayloadType.receipt;

  factory MailReceiptInnerPayload.fromJson(Map<String, dynamic> json) {
    return MailReceiptInnerPayload(
      conversationId: _string(json, 'conversationId'),
      receivedSeq: _int(json, 'receivedSeq'),
      receivedEnvelopeHash: _string(json, 'receivedEnvelopeHash'),
      receiverUserId: _string(json, 'receiverUserId'),
      receiverDeviceId: _string(json, 'receiverDeviceId'),
      receivedAt: _int(json, 'receivedAt'),
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'innerType': type.name,
        'conversationId': conversationId,
        'receivedSeq': receivedSeq,
        'receivedEnvelopeHash': receivedEnvelopeHash,
        'receiverUserId': receiverUserId,
        'receiverDeviceId': receiverDeviceId,
        'receivedAt': receivedAt,
      };
}

class MailKeyCrossCheckInnerPayload extends MailTypedInnerPayload {
  const MailKeyCrossCheckInnerPayload({
    required this.conversationId,
    required this.keyPackageId,
    required this.keyPackageHash,
    required this.crossCheckChannel,
    required this.senderDeviceId,
    required this.createdAt,
  });

  final String conversationId;
  final String keyPackageId;
  final String keyPackageHash;
  final String crossCheckChannel;
  final String senderDeviceId;
  final int createdAt;

  @override
  MailInnerPayloadType get type => MailInnerPayloadType.keyCrossCheck;

  factory MailKeyCrossCheckInnerPayload.fromJson(Map<String, dynamic> json) {
    return MailKeyCrossCheckInnerPayload(
      conversationId: _string(json, 'conversationId'),
      keyPackageId: _string(json, 'keyPackageId'),
      keyPackageHash: _string(json, 'keyPackageHash'),
      crossCheckChannel: _string(json, 'crossCheckChannel'),
      senderDeviceId: _string(json, 'senderDeviceId'),
      createdAt: _int(json, 'createdAt'),
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'innerType': type.name,
        'conversationId': conversationId,
        'keyPackageId': keyPackageId,
        'keyPackageHash': keyPackageHash,
        'crossCheckChannel': crossCheckChannel,
        'senderDeviceId': senderDeviceId,
        'createdAt': createdAt,
      };
}

class MailKeyPackageInnerPayload extends MailTypedInnerPayload {
  const MailKeyPackageInnerPayload({
    required this.conversationId,
    required this.conversationEpoch,
    required this.keyPackageId,
    required this.encryptedKeyEnvelope,
    required this.recipientDeviceId,
    required this.senderDeviceId,
    required this.createdAt,
  });

  final String conversationId;
  final int conversationEpoch;
  final String keyPackageId;
  final String encryptedKeyEnvelope;
  final String recipientDeviceId;
  final String senderDeviceId;
  final int createdAt;

  @override
  MailInnerPayloadType get type => MailInnerPayloadType.keyPackage;

  factory MailKeyPackageInnerPayload.fromJson(Map<String, dynamic> json) {
    return MailKeyPackageInnerPayload(
      conversationId: _string(json, 'conversationId'),
      conversationEpoch: _int(json, 'conversationEpoch'),
      keyPackageId: _string(json, 'keyPackageId'),
      encryptedKeyEnvelope: _string(json, 'encryptedKeyEnvelope'),
      recipientDeviceId: _string(json, 'recipientDeviceId'),
      senderDeviceId: _string(json, 'senderDeviceId'),
      createdAt: _int(json, 'createdAt'),
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'innerType': type.name,
        'conversationId': conversationId,
        'conversationEpoch': conversationEpoch,
        'keyPackageId': keyPackageId,
        'encryptedKeyEnvelope': encryptedKeyEnvelope,
        'recipientDeviceId': recipientDeviceId,
        'senderDeviceId': senderDeviceId,
        'createdAt': createdAt,
      };
}

class MailResendRequestInnerPayload extends MailTypedInnerPayload {
  const MailResendRequestInnerPayload({
    required this.conversationId,
    required this.missingSeq,
    required this.requesterDeviceId,
    required this.createdAt,
  });

  final String conversationId;
  final List<int> missingSeq;
  final String requesterDeviceId;
  final int createdAt;

  @override
  MailInnerPayloadType get type => MailInnerPayloadType.resendRequest;

  factory MailResendRequestInnerPayload.fromJson(Map<String, dynamic> json) {
    return MailResendRequestInnerPayload(
      conversationId: _string(json, 'conversationId'),
      missingSeq: _intList(json, 'missingSeq'),
      requesterDeviceId: _string(json, 'requesterDeviceId'),
      createdAt: _int(json, 'createdAt'),
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'innerType': type.name,
        'conversationId': conversationId,
        'missingSeq': missingSeq,
        'requesterDeviceId': requesterDeviceId,
        'createdAt': createdAt,
      };
}

class MailRevokeInnerPayload extends MailTypedInnerPayload {
  const MailRevokeInnerPayload({
    required this.conversationId,
    required this.targetSeq,
    required this.reasonCode,
    required this.createdAt,
  });

  final String conversationId;
  final int targetSeq;
  final String reasonCode;
  final int createdAt;

  @override
  MailInnerPayloadType get type => MailInnerPayloadType.revoke;

  factory MailRevokeInnerPayload.fromJson(Map<String, dynamic> json) {
    return MailRevokeInnerPayload(
      conversationId: _string(json, 'conversationId'),
      targetSeq: _int(json, 'targetSeq'),
      reasonCode: _string(json, 'reasonCode'),
      createdAt: _int(json, 'createdAt'),
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'innerType': type.name,
        'conversationId': conversationId,
        'targetSeq': targetSeq,
        'reasonCode': reasonCode,
        'createdAt': createdAt,
      };
}

class MailAttachmentManifestInnerPayload extends MailTypedInnerPayload {
  const MailAttachmentManifestInnerPayload({
    required this.conversationId,
    required this.attachmentId,
    required this.fileName,
    required this.mimeType,
    required this.fileSize,
    required this.chunkSize,
    required this.chunkCount,
    required this.chunkHashList,
    required this.fileHash,
    required this.senderUserId,
    required this.senderDeviceId,
    required this.createdAt,
  });

  final String conversationId;
  final String attachmentId;
  final String fileName;
  final String mimeType;
  final int fileSize;
  final int chunkSize;
  final int chunkCount;
  final List<String> chunkHashList;
  final String fileHash;
  final String senderUserId;
  final String senderDeviceId;
  final int createdAt;

  @override
  MailInnerPayloadType get type => MailInnerPayloadType.attachmentManifest;

  factory MailAttachmentManifestInnerPayload.fromJson(
    Map<String, dynamic> json,
  ) {
    return MailAttachmentManifestInnerPayload(
      conversationId: _string(json, 'conversationId'),
      attachmentId: _string(json, 'attachmentId'),
      fileName: _string(json, 'fileName'),
      mimeType: _string(json, 'mimeType'),
      fileSize: _int(json, 'fileSize'),
      chunkSize: _int(json, 'chunkSize'),
      chunkCount: _int(json, 'chunkCount'),
      chunkHashList: _stringList(json, 'chunkHashList'),
      fileHash: _string(json, 'fileHash'),
      senderUserId: _string(json, 'senderUserId'),
      senderDeviceId: _string(json, 'senderDeviceId'),
      createdAt: _int(json, 'createdAt'),
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'innerType': type.name,
        'conversationId': conversationId,
        'attachmentId': attachmentId,
        'fileName': fileName,
        'mimeType': mimeType,
        'fileSize': fileSize,
        'chunkSize': chunkSize,
        'chunkCount': chunkCount,
        'chunkHashList': chunkHashList,
        'fileHash': fileHash,
        'senderUserId': senderUserId,
        'senderDeviceId': senderDeviceId,
        'createdAt': createdAt,
      };
}

class MailAttachmentChunkInnerPayload extends MailTypedInnerPayload {
  const MailAttachmentChunkInnerPayload({
    required this.conversationId,
    required this.attachmentId,
    required this.chunkIndex,
    required this.chunkCount,
    required this.chunkHash,
    required this.chunkCiphertext,
    required this.senderDeviceId,
    required this.createdAt,
  });

  final String conversationId;
  final String attachmentId;
  final int chunkIndex;
  final int chunkCount;
  final String chunkHash;
  final String chunkCiphertext;
  final String senderDeviceId;
  final int createdAt;

  @override
  MailInnerPayloadType get type => MailInnerPayloadType.attachmentChunk;

  factory MailAttachmentChunkInnerPayload.fromJson(Map<String, dynamic> json) {
    return MailAttachmentChunkInnerPayload(
      conversationId: _string(json, 'conversationId'),
      attachmentId: _string(json, 'attachmentId'),
      chunkIndex: _int(json, 'chunkIndex'),
      chunkCount: _int(json, 'chunkCount'),
      chunkHash: _string(json, 'chunkHash'),
      chunkCiphertext: _string(json, 'chunkCiphertext'),
      senderDeviceId: _string(json, 'senderDeviceId'),
      createdAt: _int(json, 'createdAt'),
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'innerType': type.name,
        'conversationId': conversationId,
        'attachmentId': attachmentId,
        'chunkIndex': chunkIndex,
        'chunkCount': chunkCount,
        'chunkHash': chunkHash,
        'chunkCiphertext': chunkCiphertext,
        'senderDeviceId': senderDeviceId,
        'createdAt': createdAt,
      };
}

class MailInnerPayloadParser {
  const MailInnerPayloadParser();

  MailTypedInnerPayload parse(Map<String, dynamic> json) {
    final typeName = json['innerType']?.toString();
    final type = MailInnerPayloadType.values.firstWhere(
      (value) => value.name == typeName,
      orElse: () => throw const FormatException('Unsupported inner payload.'),
    );
    return switch (type) {
      MailInnerPayloadType.message => MailMessageInnerPayload.fromJson(json),
      MailInnerPayloadType.receipt => MailReceiptInnerPayload.fromJson(json),
      MailInnerPayloadType.keyCrossCheck =>
        MailKeyCrossCheckInnerPayload.fromJson(json),
      MailInnerPayloadType.keyPackage =>
        MailKeyPackageInnerPayload.fromJson(json),
      MailInnerPayloadType.resendRequest =>
        MailResendRequestInnerPayload.fromJson(json),
      MailInnerPayloadType.revoke => MailRevokeInnerPayload.fromJson(json),
      MailInnerPayloadType.attachmentManifest =>
        MailAttachmentManifestInnerPayload.fromJson(json),
      MailInnerPayloadType.attachmentChunk =>
        MailAttachmentChunkInnerPayload.fromJson(json),
    };
  }
}

class MailInnerPayloadBuilder {
  const MailInnerPayloadBuilder();

  MailResendRequestInnerPayload buildResendRequest({
    required String conversationId,
    required List<int> missingSeq,
    required String requesterDeviceId,
    required int createdAt,
  }) {
    if (missingSeq.isEmpty) {
      throw const FormatException('Missing sequence list is empty.');
    }
    final normalized = missingSeq.toSet().toList()..sort();
    return MailResendRequestInnerPayload(
      conversationId: conversationId,
      missingSeq: normalized,
      requesterDeviceId: requesterDeviceId,
      createdAt: createdAt,
    );
  }
}

String _string(Map<String, dynamic> json, String key) {
  final value = json[key]?.toString();
  if (value == null || value.isEmpty) {
    throw FormatException('Inner payload field is missing: $key');
  }
  return value;
}

int _int(Map<String, dynamic> json, String key) {
  final value = int.tryParse(json[key]?.toString() ?? '');
  if (value == null) {
    throw FormatException('Inner payload field is not an integer: $key');
  }
  return value;
}

List<String> _stringList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) {
    throw FormatException('Inner payload field is not a list: $key');
  }
  return value.map((item) => item.toString()).toList(growable: false);
}

List<int> _intList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) {
    throw FormatException('Inner payload field is not a list: $key');
  }
  return value.map((item) {
    final parsed = int.tryParse(item.toString());
    if (parsed == null) {
      throw FormatException('Inner payload field is not an int list: $key');
    }
    return parsed;
  }).toList(growable: false);
}

Map<String, Object?> _map(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! Map<String, dynamic>) {
    throw FormatException('Inner payload field is not an object: $key');
  }
  return Map<String, Object?>.from(value);
}
