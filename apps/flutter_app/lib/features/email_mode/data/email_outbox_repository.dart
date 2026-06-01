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

enum EmailOutboxPackageRole {
  keyPackage,
  keyCrossCheck,
  message,
  attachmentManifest,
  attachmentChunk,
  receipt,
  resendRequest,
  revoke,
  other,
}

extension EmailOutboxPackageRoleX on EmailOutboxPackageRole {
  int get priority {
    return switch (this) {
      EmailOutboxPackageRole.keyPackage => 0,
      EmailOutboxPackageRole.keyCrossCheck => 1,
      EmailOutboxPackageRole.message => 2,
      EmailOutboxPackageRole.attachmentManifest => 3,
      EmailOutboxPackageRole.attachmentChunk => 4,
      EmailOutboxPackageRole.receipt => 5,
      EmailOutboxPackageRole.resendRequest => 6,
      EmailOutboxPackageRole.revoke => 7,
      EmailOutboxPackageRole.other => 8,
    };
  }

  String get label {
    return switch (this) {
      EmailOutboxPackageRole.keyPackage => 'keyPackage',
      EmailOutboxPackageRole.keyCrossCheck => 'keyCrossCheck',
      EmailOutboxPackageRole.message => 'message',
      EmailOutboxPackageRole.attachmentManifest => 'attachmentManifest',
      EmailOutboxPackageRole.attachmentChunk => 'attachmentChunk',
      EmailOutboxPackageRole.receipt => 'receipt',
      EmailOutboxPackageRole.resendRequest => 'resendRequest',
      EmailOutboxPackageRole.revoke => 'revoke',
      EmailOutboxPackageRole.other => 'other',
    };
  }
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
    this.sendOrder = 0,
    this.dependencyTaskIds = const [],
    this.parentKeyPackageTaskId,
    this.packageRole = EmailOutboxPackageRole.other,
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
  final int sendOrder;
  final List<String> dependencyTaskIds;
  final String? parentKeyPackageTaskId;
  final EmailOutboxPackageRole packageRole;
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
      sendOrder: int.tryParse(json['sendOrder']?.toString() ?? '') ?? 0,
      dependencyTaskIds: (json['dependencyTaskIds'] is List
              ? json['dependencyTaskIds'] as List
              : const [])
          .map((item) => item.toString())
          .where((item) => item.isNotEmpty)
          .toList(growable: false),
      parentKeyPackageTaskId: json['parentKeyPackageTaskId']?.toString(),
      packageRole: EmailOutboxPackageRole.values.firstWhere(
        (role) => role.name == json['packageRole']?.toString(),
        orElse: () => _roleFromPayloadType(json['innerPayloadType']),
      ),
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
        'sendOrder': sendOrder,
        if (dependencyTaskIds.isNotEmpty)
          'dependencyTaskIds': dependencyTaskIds,
        if (parentKeyPackageTaskId != null)
          'parentKeyPackageTaskId': parentKeyPackageTaskId,
        'packageRole': packageRole.name,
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
    int? sendOrder,
    List<String>? dependencyTaskIds,
    String? parentKeyPackageTaskId,
    EmailOutboxPackageRole? packageRole,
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
      sendOrder: sendOrder ?? this.sendOrder,
      dependencyTaskIds: dependencyTaskIds ?? this.dependencyTaskIds,
      parentKeyPackageTaskId:
          parentKeyPackageTaskId ?? this.parentKeyPackageTaskId,
      packageRole: packageRole ?? this.packageRole,
      retryCount: retryCount ?? this.retryCount,
      maxRetryCount: maxRetryCount ?? this.maxRetryCount,
      nextRetryAt: nextRetryAt ?? this.nextRetryAt,
    );
  }
}

EmailOutboxPackageRole _roleFromPayloadType(Object? value) {
  return switch (value?.toString()) {
    'keyPackage' => EmailOutboxPackageRole.keyPackage,
    'keyCrossCheck' => EmailOutboxPackageRole.keyCrossCheck,
    'message' => EmailOutboxPackageRole.message,
    'attachmentManifest' => EmailOutboxPackageRole.attachmentManifest,
    'attachmentChunk' => EmailOutboxPackageRole.attachmentChunk,
    'receipt' => EmailOutboxPackageRole.receipt,
    'resendRequest' => EmailOutboxPackageRole.resendRequest,
    'revoke' => EmailOutboxPackageRole.revoke,
    _ => EmailOutboxPackageRole.other,
  };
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

  Future<List<EmailOutboxTask>> listTasksInSendOrder(
    String userId, {
    String? targetId,
    EmailOutboxTaskStatus? status,
  }) async {
    final tasks = await listTasks(userId, targetId: targetId, status: status);
    return [...tasks]..sort(compareSendOrder);
  }

  static int compareSendOrder(EmailOutboxTask left, EmailOutboxTask right) {
    final conversation = (left.conversationId ?? left.targetId)
        .compareTo(right.conversationId ?? right.targetId);
    if (conversation != 0) return conversation;
    final leftVersion = left.keyVersion ?? 0;
    final rightVersion = right.keyVersion ?? 0;
    if (leftVersion != rightVersion) return leftVersion.compareTo(rightVersion);
    final role =
        left.packageRole.priority.compareTo(right.packageRole.priority);
    if (role != 0) return role;
    if (left.sendOrder != right.sendOrder) {
      return left.sendOrder.compareTo(right.sendOrder);
    }
    return left.createdAt.compareTo(right.createdAt);
  }

  Future<bool> dependenciesSatisfied(
      String userId, EmailOutboxTask task) async {
    if (task.dependencyTaskIds.isEmpty) return true;
    final tasks = await listTasks(userId);
    final byId = {for (final item in tasks) item.id: item};
    for (final dependencyId in task.dependencyTaskIds) {
      final dependency = byId[dependencyId];
      if (dependency?.status != EmailOutboxTaskStatus.sent) return false;
    }
    return true;
  }

  Future<EmailOutboxTask?> keyPackageFor(
    String userId,
    EmailOutboxTask task,
  ) async {
    if (task.parentKeyPackageTaskId != null &&
        task.parentKeyPackageTaskId!.isNotEmpty) {
      for (final item in await listTasks(userId)) {
        if (item.id == task.parentKeyPackageTaskId) return item;
      }
    }
    final conversationId = task.conversationId;
    final keyVersion = task.keyVersion;
    if (conversationId == null || keyVersion == null) return null;
    final candidates = (await listTasks(userId))
        .where((item) =>
            item.conversationId == conversationId &&
            item.keyVersion == keyVersion &&
            item.packageRole == EmailOutboxPackageRole.keyPackage)
        .toList()
      ..sort(compareSendOrder);
    return candidates.isEmpty ? null : candidates.first;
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
