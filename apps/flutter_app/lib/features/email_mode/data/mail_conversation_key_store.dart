import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class MailConversationKeyRecord {
  const MailConversationKeyRecord({
    required this.userId,
    required this.conversationId,
    required this.keyVersion,
    required this.keyHint,
    required this.keyBytes,
    required this.createdAt,
    required this.source,
    this.senderDeviceId,
    this.recipientDeviceId,
  });

  final String userId;
  final String conversationId;
  final int keyVersion;
  final String keyHint;
  final String keyBytes;
  final int createdAt;
  final String source;
  final String? senderDeviceId;
  final String? recipientDeviceId;

  factory MailConversationKeyRecord.fromJson(Map<String, dynamic> json) {
    return MailConversationKeyRecord(
      userId: json['userId']?.toString() ?? '',
      conversationId: json['conversationId']?.toString() ?? '',
      keyVersion: int.tryParse(json['keyVersion']?.toString() ?? '') ?? 0,
      keyHint: json['keyHint']?.toString() ?? '',
      keyBytes: json['keyBytes']?.toString() ?? '',
      createdAt: int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      source: json['source']?.toString() ?? 'unknown',
      senderDeviceId: json['senderDeviceId']?.toString(),
      recipientDeviceId: json['recipientDeviceId']?.toString(),
    );
  }

  Map<String, Object?> toJson() => {
        'userId': userId,
        'conversationId': conversationId,
        'keyVersion': keyVersion,
        'keyHint': keyHint,
        'keyBytes': keyBytes,
        'createdAt': createdAt,
        'source': source,
        if (senderDeviceId != null) 'senderDeviceId': senderDeviceId,
        if (recipientDeviceId != null) 'recipientDeviceId': recipientDeviceId,
      };
}

class MailConversationKeyStore {
  MailConversationKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _indexKey(String userId) => 'emailMode.$userId.conversationKeys';

  Future<List<MailConversationKeyRecord>> list(String userId) async {
    final raw = await _storage.read(key: _indexKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(MailConversationKeyRecord.fromJson)
        .where((record) =>
            record.userId == userId &&
            record.conversationId.isNotEmpty &&
            record.keyHint.isNotEmpty &&
            record.keyBytes.isNotEmpty)
        .toList(growable: false);
  }

  Future<MailConversationKeyRecord?> readByHint(
    String userId,
    String keyHint,
  ) async {
    for (final record in await list(userId)) {
      if (record.keyHint == keyHint) return record;
    }
    return null;
  }

  Future<MailConversationKeyRecord?> readLatest(
    String userId,
    String conversationId,
  ) async {
    final records = (await list(userId))
        .where((record) => record.conversationId == conversationId)
        .toList()
      ..sort((a, b) => b.keyVersion.compareTo(a.keyVersion));
    return records.isEmpty ? null : records.first;
  }

  Future<void> write(MailConversationKeyRecord record) async {
    final records = [...await list(record.userId)];
    records.removeWhere(
      (item) =>
          item.conversationId == record.conversationId &&
          item.keyVersion == record.keyVersion,
    );
    records.add(record);
    records.sort((a, b) {
      final byConversation = a.conversationId.compareTo(b.conversationId);
      if (byConversation != 0) return byConversation;
      return a.keyVersion.compareTo(b.keyVersion);
    });
    await _storage.write(
      key: _indexKey(record.userId),
      value: jsonEncode(records.map((record) => record.toJson()).toList()),
    );
  }
}
