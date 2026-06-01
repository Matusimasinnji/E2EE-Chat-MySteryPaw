import 'dart:convert';

import 'package:crypto/crypto.dart';

const safetyCodeQrType = 'contact-security-code';

class SafetyCodeQrProfile {
  const SafetyCodeQrProfile({
    required this.type,
    required this.version,
    required this.contactId,
    required this.identityFingerprint,
    required this.deviceFingerprint,
    required this.createdAt,
    required this.signature,
  });

  final String type;
  final int version;
  final String contactId;
  final String identityFingerprint;
  final String deviceFingerprint;
  final int createdAt;
  final String signature;

  Map<String, Object?> toJson({bool includeSignature = true}) => {
        'type': type,
        'version': version,
        'contactId': contactId,
        'identityFingerprint': identityFingerprint,
        'deviceFingerprint': deviceFingerprint,
        'createdAt': createdAt,
        if (includeSignature) 'signature': signature,
      };

  String encode() => jsonEncode(toJson());

  static Future<SafetyCodeQrProfile> create({
    required String contactId,
    required String identityFingerprint,
    required String deviceFingerprint,
    required Future<String> Function(String canonicalPayload) sign,
  }) async {
    final profile = SafetyCodeQrProfile(
      type: safetyCodeQrType,
      version: 1,
      contactId: contactId,
      identityFingerprint: identityFingerprint,
      deviceFingerprint: deviceFingerprint,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      signature: '',
    );
    final canonical = canonicalJson(profile.toJson(includeSignature: false));
    return profile.copyWith(signature: await sign(canonical));
  }

  static SafetyCodeQrProfile parse(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid safety QR payload.');
    }
    final type = decoded['type']?.toString() ?? '';
    if (type != safetyCodeQrType) {
      throw const FormatException('Invalid safety QR type.');
    }
    return SafetyCodeQrProfile(
      type: type,
      version: int.tryParse(decoded['version']?.toString() ?? '') ?? 0,
      contactId: decoded['contactId']?.toString() ?? '',
      identityFingerprint: decoded['identityFingerprint']?.toString() ?? '',
      deviceFingerprint: decoded['deviceFingerprint']?.toString() ?? '',
      createdAt: int.tryParse(decoded['createdAt']?.toString() ?? '') ?? 0,
      signature: decoded['signature']?.toString() ?? '',
    );
  }

  String canonicalPayload() => canonicalJson(toJson(includeSignature: false));

  bool hasExpectedFingerprint(String fingerprint) {
    return _normalizeFingerprint(identityFingerprint) ==
        _normalizeFingerprint(fingerprint);
  }

  SafetyCodeQrProfile copyWith({String? signature}) {
    return SafetyCodeQrProfile(
      type: type,
      version: version,
      contactId: contactId,
      identityFingerprint: identityFingerprint,
      deviceFingerprint: deviceFingerprint,
      createdAt: createdAt,
      signature: signature ?? this.signature,
    );
  }
}

String canonicalJson(Object? value) {
  return jsonEncode(_canonicalValue(value));
}

String unsignedSafetyProfileDigest(SafetyCodeQrProfile profile) {
  return sha256.convert(utf8.encode(profile.canonicalPayload())).toString();
}

Object? _canonicalValue(Object? value) {
  if (value == null) return null;
  if (value is List) {
    return value.map(_canonicalValue).toList(growable: false);
  }
  if (value is Map) {
    final result = <String, Object?>{};
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    for (final key in keys) {
      final child = value[key];
      if (child == null) continue;
      result[key] = _canonicalValue(child);
    }
    return result;
  }
  return value;
}

String _normalizeFingerprint(String value) {
  return value.replaceAll(':', '').replaceAll(' ', '').toLowerCase();
}
