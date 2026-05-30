import 'dart:convert';

import 'package:crypto/crypto.dart';

class SafetyCode {
  const SafetyCode({
    required this.displayCode,
    required this.shortFingerprint,
    required this.rawHashHex,
    required this.canonicalPayload,
  });

  static const version = 'E2EE_CHAT_SAFETY_CODE_V1';

  final String displayCode;
  final String shortFingerprint;
  final String rawHashHex;
  final String canonicalPayload;

  static SafetyCode generate({
    required String myUserId,
    required String peerUserId,
    required String myIdentityPublicKey,
    required String peerIdentityPublicKey,
  }) {
    final pairs = [
      _SafetyCodeParticipant(myUserId.trim(), myIdentityPublicKey.trim()),
      _SafetyCodeParticipant(peerUserId.trim(), peerIdentityPublicKey.trim()),
    ]..sort((a, b) {
        final byUser = a.userId.compareTo(b.userId);
        if (byUser != 0) return byUser;
        return a.identityPublicKey.compareTo(b.identityPublicKey);
      });

    final payload = [
      version,
      for (final participant in pairs) participant.userId,
      for (final participant in pairs) participant.identityPublicKey,
    ].join('\n');
    final hash = sha256.convert(utf8.encode(payload));
    final rawHashHex = hash.toString();
    final number =
        BigInt.parse(rawHashHex, radix: 16) % BigInt.from(10).pow(60);
    final digits = number.toString().padLeft(60, '0');
    final groups = <String>[];
    for (var i = 0; i < digits.length; i += 5) {
      groups.add(digits.substring(i, i + 5));
    }
    return SafetyCode(
      displayCode: groups.join(' '),
      shortFingerprint: rawHashHex
          .substring(0, 16)
          .toUpperCase()
          .replaceAllMapped(
            RegExp(r'.{4}'),
            (match) => '${match.group(0)}:',
          )
          .replaceFirst(RegExp(r':$'), ''),
      rawHashHex: rawHashHex,
      canonicalPayload: payload,
    );
  }
}

class _SafetyCodeParticipant {
  const _SafetyCodeParticipant(this.userId, this.identityPublicKey);

  final String userId;
  final String identityPublicKey;
}
