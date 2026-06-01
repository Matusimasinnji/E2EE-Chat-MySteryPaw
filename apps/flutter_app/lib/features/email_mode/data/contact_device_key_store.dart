import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../conversations/data/conversation_dtos.dart';

class ContactDeviceKeyRecord {
  const ContactDeviceKeyRecord({
    required this.userId,
    required this.contactId,
    required this.peerUserId,
    required this.device,
    required this.importedAt,
    required this.source,
    this.verifiedAt,
    this.revoked = false,
  });

  final String userId;
  final String contactId;
  final String peerUserId;
  final DevicePublicKeys device;
  final int importedAt;
  final String source;
  final int? verifiedAt;
  final bool revoked;

  bool get verified => verifiedAt != null && verifiedAt! > 0 && !revoked;

  factory ContactDeviceKeyRecord.fromJson(Map<String, dynamic> json) {
    final deviceJson = json['device'];
    return ContactDeviceKeyRecord(
      userId: json['userId']?.toString() ?? '',
      contactId: json['contactId']?.toString() ?? '',
      peerUserId: json['peerUserId']?.toString() ?? '',
      device: DevicePublicKeys.fromJson(
        deviceJson is Map<String, dynamic> ? deviceJson : const {},
      ),
      importedAt: int.tryParse(json['importedAt']?.toString() ?? '') ?? 0,
      source: json['source']?.toString() ?? 'manual',
      verifiedAt: int.tryParse(json['verifiedAt']?.toString() ?? ''),
      revoked: json['revoked'] == true,
    );
  }

  Map<String, Object?> toJson() => {
        'userId': userId,
        'contactId': contactId,
        'peerUserId': peerUserId,
        'device': {
          'keyId': device.keyId,
          'deviceId': device.deviceId,
          'identityPublicKey': device.identityPublicKey,
          'identityAlgorithm': device.identityAlgorithm,
          'encryptionPublicKey': device.encryptionPublicKey,
          'encryptionAlgorithm': device.encryptionAlgorithm,
          'publicFingerprint': device.publicFingerprint,
          if (device.keySignature != null) 'keySignature': device.keySignature,
          if (device.createdAt != null) 'createdAt': device.createdAt,
          'isActive': device.isActive,
        },
        'importedAt': importedAt,
        'source': source,
        if (verifiedAt != null) 'verifiedAt': verifiedAt,
        'revoked': revoked,
      };
}

class ContactDeviceKeyStore {
  ContactDeviceKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _key(String userId, String contactId) =>
      'emailMode.$userId.contactDeviceKeys.$contactId';

  Future<List<ContactDeviceKeyRecord>> list(
    String userId,
    String contactId,
  ) async {
    final raw = await _storage.read(key: _key(userId, contactId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(ContactDeviceKeyRecord.fromJson)
        .where((record) =>
            record.userId == userId &&
            record.contactId == contactId &&
            record.device.deviceId.isNotEmpty &&
            record.device.encryptionPublicKey.isNotEmpty)
        .toList(growable: false);
  }

  Future<ContactDeviceKeyRecord?> firstUsable(
    String userId,
    String contactId,
  ) async {
    final records = await list(userId, contactId);
    final verified = records
        .where((record) => record.verified && record.device.isActive)
        .toList();
    if (verified.isNotEmpty) return verified.first;
    final active = records
        .where((record) => !record.revoked && record.device.isActive)
        .toList();
    return active.isEmpty ? null : active.first;
  }

  Future<void> upsert(ContactDeviceKeyRecord record) async {
    final records = [...await list(record.userId, record.contactId)];
    records.removeWhere(
      (item) =>
          item.device.deviceId == record.device.deviceId ||
          item.device.keyId == record.device.keyId,
    );
    records.add(record);
    await _storage.write(
      key: _key(record.userId, record.contactId),
      value: jsonEncode(records.map((record) => record.toJson()).toList()),
    );
  }
}
