import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum MailPackageImportStatus {
  accepted,
  pendingVerification,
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
        if (note != null) 'note': note,
      };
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

  Future<MailPackageImportDecision> inspectOuterPackage({
    required String userId,
    required String packageId,
  }) async {
    final ids = await importedPackageIds(userId);
    if (ids.contains(packageId)) {
      return const MailPackageImportDecision(
        status: MailPackageImportStatus.duplicatePackage,
        message: '该加密包已经导入过',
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
        message: '该加密包已经导入过',
      );
    }
    if (records.any((record) => record.innerPackageId == innerPackageId)) {
      return const MailPackageImportDecision(
        status: MailPackageImportStatus.duplicateInnerPackage,
        message: '该加密包已经导入过',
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
        message: '该序号已经导入或早于本地确认序号',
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
        message: '检测到缺少第 ${missing.join(', ')} 包',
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
        message: 'hash 链不连续',
      );
    }
    return const MailPackageImportDecision(
      status: MailPackageImportStatus.accepted,
    );
  }
}
