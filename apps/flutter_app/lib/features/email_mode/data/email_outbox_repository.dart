import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/auth/session_controller.dart';

enum EmailOutboxTargetType {
  contact,
  customRecipient,
}

enum EmailOutboxTaskStatus {
  draft,
  ready,
  copied,
  manualSent,
  sending,
  sent,
  failed,
  cancelled,
}

class EmailOutboxTask {
  const EmailOutboxTask({
    required this.id,
    required this.userId,
    required this.targetType,
    required this.targetId,
    required this.toEmail,
    required this.fromAccountId,
    required this.packageId,
    required this.mailBody,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.error,
    this.isPlaceholderPackage = false,
    this.innerPayloadType,
    this.conversationId,
    this.plaintextPreviewLocalOnly,
    this.keyVersion,
    this.cryptoModeOverride,
    this.retryCount = 0,
    this.maxRetryCount = 3,
    this.nextRetryAt,
  });

  final String id;
  final String userId;
  final EmailOutboxTargetType targetType;
  final String targetId;
  final String toEmail;
  final String fromAccountId;
  final String packageId;
  final String mailBody;
  final EmailOutboxTaskStatus status;
  final String? error;
  final int createdAt;
  final int updatedAt;
  final bool isPlaceholderPackage;
  final String? innerPayloadType;
  final String? conversationId;
  final String? plaintextPreviewLocalOnly;
  final int? keyVersion;
  final String? cryptoModeOverride;
  final int retryCount;
  final int maxRetryCount;
  final int? nextRetryAt;

  bool get localDevOnly => error?.contains('local-dev-only') == true;

  String get cryptoMode {
    if (cryptoModeOverride != null && cryptoModeOverride!.isNotEmpty) {
      return cryptoModeOverride!;
    }
    if (isPlaceholderPackage) return 'placeholder';
    if (localDevOnly) return 'local-dev-only';
    return 'mail-package';
  }

  factory EmailOutboxTask.fromJson(Map<String, dynamic> json) {
    return EmailOutboxTask(
      id: json['id']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      targetType: EmailOutboxTargetType.values.firstWhere(
        (type) => type.name == json['targetType']?.toString(),
        orElse: () => EmailOutboxTargetType.customRecipient,
      ),
      targetId: json['targetId']?.toString() ?? '',
      toEmail: json['toEmail']?.toString() ?? '',
      fromAccountId: json['fromAccountId']?.toString() ?? '',
      packageId: json['packageId']?.toString() ?? '',
      mailBody: json['mailBody']?.toString() ?? '',
      status: EmailOutboxTaskStatus.values.firstWhere(
        (status) => status.name == json['status']?.toString(),
        orElse: () => EmailOutboxTaskStatus.ready,
      ),
      error: json['error']?.toString(),
      createdAt: int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      updatedAt: int.tryParse(json['updatedAt']?.toString() ?? '') ?? 0,
      isPlaceholderPackage: json['isPlaceholderPackage'] == true,
      innerPayloadType: json['innerPayloadType']?.toString(),
      conversationId: json['conversationId']?.toString(),
      plaintextPreviewLocalOnly: json['plaintextPreviewLocalOnly']?.toString(),
      keyVersion: int.tryParse(json['keyVersion']?.toString() ?? ''),
      cryptoModeOverride: json['cryptoModeOverride']?.toString(),
      retryCount: int.tryParse(json['retryCount']?.toString() ?? '') ?? 0,
      maxRetryCount: int.tryParse(json['maxRetryCount']?.toString() ?? '') ?? 3,
      nextRetryAt: int.tryParse(json['nextRetryAt']?.toString() ?? ''),
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'userId': userId,
        'targetType': targetType.name,
        'targetId': targetId,
        'toEmail': toEmail,
        'fromAccountId': fromAccountId,
        'packageId': packageId,
        'mailBody': mailBody,
        'status': status.name,
        'isPlaceholderPackage': isPlaceholderPackage,
        if (innerPayloadType != null) 'innerPayloadType': innerPayloadType,
        if (conversationId != null) 'conversationId': conversationId,
        if (plaintextPreviewLocalOnly != null)
          'plaintextPreviewLocalOnly': plaintextPreviewLocalOnly,
        if (keyVersion != null) 'keyVersion': keyVersion,
        if (cryptoModeOverride != null && cryptoModeOverride!.isNotEmpty)
          'cryptoModeOverride': cryptoModeOverride,
        'retryCount': retryCount,
        'maxRetryCount': maxRetryCount,
        if (nextRetryAt != null) 'nextRetryAt': nextRetryAt,
        if (error != null && error!.isNotEmpty) 'error': error,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  EmailOutboxTask copyWith({
    EmailOutboxTaskStatus? status,
    String? error,
    int? updatedAt,
    int? retryCount,
    int? maxRetryCount,
    int? nextRetryAt,
  }) {
    return EmailOutboxTask(
      id: id,
      userId: userId,
      targetType: targetType,
      targetId: targetId,
      toEmail: toEmail,
      fromAccountId: fromAccountId,
      packageId: packageId,
      mailBody: mailBody,
      status: status ?? this.status,
      error: error ?? this.error,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isPlaceholderPackage: isPlaceholderPackage,
      innerPayloadType: innerPayloadType,
      conversationId: conversationId,
      plaintextPreviewLocalOnly: plaintextPreviewLocalOnly,
      keyVersion: keyVersion,
      cryptoModeOverride: cryptoModeOverride,
      retryCount: retryCount ?? this.retryCount,
      maxRetryCount: maxRetryCount ?? this.maxRetryCount,
      nextRetryAt: nextRetryAt ?? this.nextRetryAt,
    );
  }
}

extension EmailOutboxTaskStatusX on EmailOutboxTaskStatus {
  String get label {
    return switch (this) {
      EmailOutboxTaskStatus.draft => 'Draft',
      EmailOutboxTaskStatus.ready => 'Ready',
      EmailOutboxTaskStatus.copied => 'Copied',
      EmailOutboxTaskStatus.manualSent => 'Manual sent',
      EmailOutboxTaskStatus.sending => 'Sending',
      EmailOutboxTaskStatus.sent => 'Sent',
      EmailOutboxTaskStatus.failed => 'Failed',
      EmailOutboxTaskStatus.cancelled => 'Cancelled',
    };
  }
}

final emailOutboxRepositoryProvider = Provider<EmailOutboxRepository>((ref) {
  return EmailOutboxRepository();
});

final emailOutboxTasksProvider =
    FutureProvider.autoDispose<List<EmailOutboxTask>>((ref) {
  final userId = ref.watch(sessionControllerProvider).user?.id;
  if (userId == null) return Future.value(const <EmailOutboxTask>[]);
  return ref.watch(emailOutboxRepositoryProvider).listTasks(userId);
});

final emailOutboxTasksForTargetProvider = FutureProvider.autoDispose
    .family<List<EmailOutboxTask>, String>((ref, targetKey) {
  final userId = ref.watch(sessionControllerProvider).user?.id;
  if (userId == null) return Future.value(const <EmailOutboxTask>[]);
  return ref
      .watch(emailOutboxRepositoryProvider)
      .listTasks(userId, targetId: targetKey);
});

class EmailOutboxRepository {
  EmailOutboxRepository({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _key(String userId) => 'emailMode.$userId.outboxTasks';

  Future<List<EmailOutboxTask>> listTasks(
    String userId, {
    String? targetId,
    EmailOutboxTaskStatus? status,
  }) async {
    final raw = await _storage.read(key: _key(userId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final tasks = decoded
        .whereType<Map<String, dynamic>>()
        .map(EmailOutboxTask.fromJson)
        .where((task) => task.userId == userId)
        .where((task) => targetId == null || task.targetId == targetId)
        .where((task) => status == null || task.status == status)
        .toList(growable: false)
      ..sort((left, right) => right.createdAt.compareTo(left.createdAt));
    return tasks;
  }

  Future<void> saveTask(EmailOutboxTask task) async {
    final tasks = [...await listTasks(task.userId)];
    final index = tasks.indexWhere((item) => item.id == task.id);
    if (index >= 0) {
      tasks[index] = task;
    } else {
      tasks.add(task);
    }
    await _writeTasks(task.userId, tasks);
  }

  Future<void> deleteTask(String userId, String taskId) async {
    final tasks = [...await listTasks(userId)];
    tasks.removeWhere((task) => task.id == taskId);
    await _writeTasks(userId, tasks);
  }

  Future<void> clearTasks(String userId) {
    return _storage.delete(key: _key(userId));
  }

  Future<void> updateTaskStatus(
    String userId,
    String taskId,
    EmailOutboxTaskStatus status, {
    String? error,
  }) async {
    final tasks = [...await listTasks(userId)];
    final index = tasks.indexWhere((task) => task.id == taskId);
    if (index < 0) return;
    tasks[index] = tasks[index].copyWith(
      status: status,
      error: error,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _writeTasks(userId, tasks);
  }

  Future<void> markCopied(String userId, String taskId) {
    return updateTaskStatus(userId, taskId, EmailOutboxTaskStatus.copied);
  }

  Future<void> markManualSent(String userId, String taskId) {
    return updateTaskStatus(userId, taskId, EmailOutboxTaskStatus.manualSent);
  }

  Future<void> markSending(String userId, String taskId) {
    return updateTaskStatus(userId, taskId, EmailOutboxTaskStatus.sending);
  }

  Future<void> markSent(String userId, String taskId) {
    return updateTaskStatus(userId, taskId, EmailOutboxTaskStatus.sent);
  }

  Future<void> markFailed(String userId, String taskId, String error) {
    return _updateTask(userId, taskId, (task) {
      final retryCount = task.retryCount + 1;
      final backoffMinutes = (1 << (retryCount - 1).clamp(0, 5)).clamp(1, 30);
      final delay = Duration(minutes: backoffMinutes);
      return task.copyWith(
        status: EmailOutboxTaskStatus.failed,
        error: error,
        retryCount: retryCount,
        nextRetryAt: DateTime.now().add(delay).millisecondsSinceEpoch,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
    });
  }

  Future<void> cancelTask(String userId, String taskId) {
    return updateTaskStatus(userId, taskId, EmailOutboxTaskStatus.cancelled);
  }

  Future<void> restoreReady(String userId, String taskId) {
    return _updateTask(
      userId,
      taskId,
      (task) => task.copyWith(
        status: EmailOutboxTaskStatus.ready,
        retryCount: 0,
        nextRetryAt: 0,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<int> repairStaleSending(
    String userId, {
    Duration staleAfter = const Duration(minutes: 10),
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    var repaired = 0;
    final tasks = [...await listTasks(userId)];
    for (var i = 0; i < tasks.length; i += 1) {
      final task = tasks[i];
      if (task.status != EmailOutboxTaskStatus.sending) continue;
      if (now - task.updatedAt < staleAfter.inMilliseconds) continue;
      tasks[i] = task.copyWith(
        status: EmailOutboxTaskStatus.failed,
        error: 'Sending state timed out and was repaired on app start.',
        updatedAt: now,
      );
      repaired += 1;
    }
    if (repaired > 0) await _writeTasks(userId, tasks);
    return repaired;
  }

  Future<void> _updateTask(
    String userId,
    String taskId,
    EmailOutboxTask Function(EmailOutboxTask task) update,
  ) async {
    final tasks = [...await listTasks(userId)];
    final index = tasks.indexWhere((task) => task.id == taskId);
    if (index < 0) return;
    tasks[index] = update(tasks[index]);
    await _writeTasks(userId, tasks);
  }

  Future<void> _writeTasks(
    String userId,
    List<EmailOutboxTask> tasks,
  ) async {
    tasks.sort((left, right) => right.createdAt.compareTo(left.createdAt));
    await _storage.write(
      key: _key(userId),
      value: jsonEncode(tasks.map((task) => task.toJson()).toList()),
    );
  }
}
