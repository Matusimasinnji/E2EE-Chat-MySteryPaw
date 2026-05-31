import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum MailPackageImportStatus {
  accepted,
  pendingVerification,
  verifiedOuterAndInner,
  decryptedPreview,
  invalidEnvelope,
  invalidSignature,
  decryptFailed,
  unsupportedPayloadType,
  conversationNotFound,
  appliedToConversation,
  applyFailed,
  duplicatePackage,
  duplicateInnerPackage,
  duplicateMessageSeq,
  missingPackage,
  hashChainMismatch,
  rejected,
}

class MailPackageImportRecord {
  const MailPackageImportRecord({
    required this.packageId,
    required this.canonicalHash,
    required this.importedAt,
    required this.status,
    this.routingHint,
    this.keyHint,
    this.innerPackageId,
    this.conversationId,
    this.senderDeviceId,
    this.messageSeq,
    this.previousEnvelopeHash,
    this.envelopeHash,
    this.innerMessageId,
    this.appliedConversationId,
    this.appliedMessageId,
    this.appliedAt,
    this.note,
  });

  final String packageId;
  final String canonicalHash;
  final int importedAt;
  final MailPackageImportStatus status;
  final String? routingHint;
  final String? keyHint;
  final String? innerPackageId;
  final String? conversationId;
  final String? senderDeviceId;
  final int? messageSeq;
  final String? previousEnvelopeHash;
  final String? envelopeHash;
  final String? innerMessageId;
  final String? appliedConversationId;
  final String? appliedMessageId;
  final int? appliedAt;
  final String? note;

  factory MailPackageImportRecord.fromJson(Map<String, dynamic> json) {
    return MailPackageImportRecord(
      packageId: json['packageId']?.toString() ?? '',
      canonicalHash: json['canonicalHash']?.toString() ?? '',
      importedAt: int.tryParse(json['importedAt']?.toString() ?? '') ?? 0,
      status: MailPackageImportStatus.values.firstWhere(
        (status) => status.name == json['status']?.toString(),
        orElse: () => MailPackageImportStatus.pendingVerification,
      ),
      routingHint: json['routingHint']?.toString(),
      keyHint: json['keyHint']?.toString(),
      innerPackageId: json['innerPackageId']?.toString(),
      conversationId: json['conversationId']?.toString(),
      senderDeviceId: json['senderDeviceId']?.toString(),
      messageSeq: int.tryParse(json['messageSeq']?.toString() ?? ''),
      previousEnvelopeHash: json['previousEnvelopeHash']?.toString(),
      envelopeHash: json['envelopeHash']?.toString(),
      innerMessageId: json['innerMessageId']?.toString(),
      appliedConversationId: json['appliedConversationId']?.toString(),
      appliedMessageId: json['appliedMessageId']?.toString(),
      appliedAt: int.tryParse(json['appliedAt']?.toString() ?? ''),
      note: json['note']?.toString(),
    );
  }

  Map<String, Object?> toJson() => {
        'packageId': packageId,
        'canonicalHash': canonicalHash,
        'importedAt': importedAt,
        'status': status.name,
        if (routingHint != null) 'routingHint': routingHint,
        if (keyHint != null) 'keyHint': keyHint,
        if (innerPackageId != null) 'innerPackageId': innerPackageId,
        if (conversationId != null) 'conversationId': conversationId,
        if (senderDeviceId != null) 'senderDeviceId': senderDeviceId,
        if (messageSeq != null) 'messageSeq': messageSeq,
        if (previousEnvelopeHash != null)
          'previousEnvelopeHash': previousEnvelopeHash,
        if (envelopeHash != null) 'envelopeHash': envelopeHash,
        if (innerMessageId != null) 'innerMessageId': innerMessageId,
        if (appliedConversationId != null)
          'appliedConversationId': appliedConversationId,
        if (appliedMessageId != null) 'appliedMessageId': appliedMessageId,
        if (appliedAt != null) 'appliedAt': appliedAt,
        if (note != null) 'note': note,
      };

  MailPackageImportRecord copyWith({
    MailPackageImportStatus? status,
    String? innerMessageId,
    String? appliedConversationId,
    String? appliedMessageId,
    int? appliedAt,
    String? note,
  }) {
    return MailPackageImportRecord(
      packageId: packageId,
      canonicalHash: canonicalHash,
      importedAt: importedAt,
      status: status ?? this.status,
      routingHint: routingHint,
      keyHint: keyHint,
      innerPackageId: innerPackageId,
      conversationId: conversationId,
      senderDeviceId: senderDeviceId,
      messageSeq: messageSeq,
      previousEnvelopeHash: previousEnvelopeHash,
      envelopeHash: envelopeHash,
      innerMessageId: innerMessageId ?? this.innerMessageId,
      appliedConversationId:
          appliedConversationId ?? this.appliedConversationId,
      appliedMessageId: appliedMessageId ?? this.appliedMessageId,
      appliedAt: appliedAt ?? this.appliedAt,
      note: note ?? this.note,
    );
  }
}

class MailPackageImportDecision {
  const MailPackageImportDecision({
    required this.status,
    this.missingSeq = const [],
    this.message,
  });

  final MailPackageImportStatus status;
  final List<int> missingSeq;
  final String? message;

  bool get canAccept =>
      status == MailPackageImportStatus.accepted ||
      status == MailPackageImportStatus.pendingVerification ||
      status == MailPackageImportStatus.missingPackage ||
      status == MailPackageImportStatus.hashChainMismatch;
}

class MailPackageImportStore {
  MailPackageImportStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _recordsKey(String userId) => 'emailMode.$userId.importedPackages';
  String _scannedMessagesKey(String userId, String accountId) =>
      'emailMode.$userId.scannedMailMessages.$accountId';

  Future<List<MailPackageImportRecord>> readRecords(String userId) async {
    final raw = await _storage.read(key: _recordsKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(MailPackageImportRecord.fromJson)
        .toList(growable: false);
  }

  Future<Set<String>> importedPackageIds(String userId) async {
    return (await readRecords(userId))
        .map((record) => record.packageId)
        .where((id) => id.isNotEmpty)
        .toSet();
  }

  Future<Set<String>> scannedMessageIds(String userId, String accountId) async {
    final raw =
        await _storage.read(key: _scannedMessagesKey(userId, accountId));
    if (raw == null || raw.isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const {};
    return decoded.map((item) => item.toString()).toSet();
  }

  Future<void> markScannedMessageIds(
    String userId,
    String accountId,
    Iterable<String> messageIds,
  ) async {
    final ids = {
      ...await scannedMessageIds(userId, accountId),
      ...messageIds.where((id) => id.trim().isNotEmpty),
    };
    await _storage.write(
      key: _scannedMessagesKey(userId, accountId),
      value: jsonEncode(ids.toList()..sort()),
    );
  }

  Future<void> writeRecord(
    String userId,
    MailPackageImportRecord record,
  ) async {
    final records = [...await readRecords(userId)];
    records.removeWhere((item) => item.packageId == record.packageId);
    records.add(record);
    records.sort((a, b) => a.importedAt.compareTo(b.importedAt));
    await _storage.write(
      key: _recordsKey(userId),
      value: jsonEncode(records.map((record) => record.toJson()).toList()),
    );
  }

  Future<MailPackageImportRecord?> readRecord(
    String userId,
    String packageId,
  ) async {
    final records = await readRecords(userId);
    for (final record in records) {
      if (record.packageId == packageId) return record;
    }
    return null;
  }

  Future<MailPackageImportDecision> inspectOuterPackage({
    required String userId,
    required String packageId,
  }) async {
    final ids = await importedPackageIds(userId);
    if (ids.contains(packageId)) {
      return const MailPackageImportDecision(
        status: MailPackageImportStatus.duplicatePackage,
        message: 'This mail package has already been imported.',
      );
    }
    return const MailPackageImportDecision(
      status: MailPackageImportStatus.accepted,
    );
  }

  Future<MailPackageImportDecision> inspectInnerMessage({
    required String userId,
    required String packageId,
    required String innerPackageId,
    required String conversationId,
    required String senderDeviceId,
    required int messageSeq,
    required String previousEnvelopeHash,
    required bool strictVerification,
  }) async {
    final records = await readRecords(userId);
    if (records.any((record) => record.packageId == packageId)) {
      return const MailPackageImportDecision(
        status: MailPackageImportStatus.duplicatePackage,
        message: 'This mail package has already been imported.',
      );
    }
    if (records.any((record) => record.innerPackageId == innerPackageId)) {
      return const MailPackageImportDecision(
        status: MailPackageImportStatus.duplicateInnerPackage,
        message: 'This inner mail package has already been imported.',
      );
    }

    final sameSender = records
        .where((record) =>
            record.conversationId == conversationId &&
            record.senderDeviceId == senderDeviceId &&
            record.messageSeq != null)
        .toList()
      ..sort((a, b) => a.messageSeq!.compareTo(b.messageSeq!));
    if (sameSender.isEmpty) {
      return const MailPackageImportDecision(
        status: MailPackageImportStatus.accepted,
      );
    }

    final last = sameSender.last;
    final lastSeq = last.messageSeq!;
    if (messageSeq <= lastSeq) {
      return const MailPackageImportDecision(
        status: MailPackageImportStatus.duplicateMessageSeq,
        message: 'This message sequence was already imported or is stale.',
      );
    }
    if (messageSeq > lastSeq + 1) {
      final missing = [
        for (var seq = lastSeq + 1; seq < messageSeq; seq += 1) seq,
      ];
      return MailPackageImportDecision(
        status: strictVerification
            ? MailPackageImportStatus.rejected
            : MailPackageImportStatus.missingPackage,
        missingSeq: missing,
        message: 'Missing package sequence: ${missing.join(', ')}.',
      );
    }
    final expectedPrevious = last.envelopeHash;
    if (expectedPrevious != null &&
        expectedPrevious.isNotEmpty &&
        previousEnvelopeHash != expectedPrevious) {
      return MailPackageImportDecision(
        status: strictVerification
            ? MailPackageImportStatus.rejected
            : MailPackageImportStatus.hashChainMismatch,
        message: 'Hash chain is not continuous.',
      );
    }
    return const MailPackageImportDecision(
      status: MailPackageImportStatus.accepted,
    );
  }
}
