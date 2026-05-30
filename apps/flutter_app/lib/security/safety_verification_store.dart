import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SafetyVerificationRecord {
  const SafetyVerificationRecord({
    required this.peerUserId,
    required this.peerKeyId,
    required this.peerFingerprint,
    required this.safetyCodeHash,
    required this.verifiedAt,
  });

  final String peerUserId;
  final String peerKeyId;
  final String peerFingerprint;
  final String safetyCodeHash;
  final DateTime verifiedAt;

  Map<String, Object?> toJson() => {
        'peerUserId': peerUserId,
        'peerKeyId': peerKeyId,
        'peerFingerprint': peerFingerprint,
        'safetyCodeHash': safetyCodeHash,
        'verifiedAt': verifiedAt.millisecondsSinceEpoch,
      };

  factory SafetyVerificationRecord.fromJson(Map<String, dynamic> json) {
    return SafetyVerificationRecord(
      peerUserId: json['peerUserId']?.toString() ?? '',
      peerKeyId: json['peerKeyId']?.toString() ?? '',
      peerFingerprint: json['peerFingerprint']?.toString() ?? '',
      safetyCodeHash: json['safetyCodeHash']?.toString() ?? '',
      verifiedAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['verifiedAt']?.toString() ?? '') ?? 0,
      ),
    );
  }
}

enum SafetyVerificationStatus {
  verified,
  changed,
  missing,
}

class SafetyVerificationStore {
  SafetyVerificationStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _key(String myUserId, String peerUserId) =>
      'e2ee.safety.verified.$myUserId.$peerUserId';

  Future<SafetyVerificationRecord?> read({
    required String myUserId,
    required String peerUserId,
  }) async {
    final raw = await _storage.read(key: _key(myUserId, peerUserId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return SafetyVerificationRecord.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> write({
    required String myUserId,
    required SafetyVerificationRecord record,
  }) {
    return _storage.write(
      key: _key(myUserId, record.peerUserId),
      value: jsonEncode(record.toJson()),
    );
  }

  Future<void> delete({
    required String myUserId,
    required String peerUserId,
  }) {
    return _storage.delete(key: _key(myUserId, peerUserId));
  }

  Future<SafetyVerificationStatus> isStillVerified({
    required String myUserId,
    required String peerUserId,
    required String peerKeyId,
    required String peerFingerprint,
    required String safetyCodeHash,
  }) async {
    final record = await read(myUserId: myUserId, peerUserId: peerUserId);
    if (record == null) return SafetyVerificationStatus.missing;
    if (record.peerKeyId == peerKeyId &&
        record.peerFingerprint == peerFingerprint &&
        record.safetyCodeHash == safetyCodeHash) {
      return SafetyVerificationStatus.verified;
    }
    return SafetyVerificationStatus.changed;
  }
}
