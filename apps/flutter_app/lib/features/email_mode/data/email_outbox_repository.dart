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
  sending,
  sent,
  failed,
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
        if (error != null && error!.isNotEmpty) 'error': error,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };
}

extension EmailOutboxTaskStatusX on EmailOutboxTaskStatus {
  String get label {
    return switch (this) {
      EmailOutboxTaskStatus.draft => '草稿',
      EmailOutboxTaskStatus.ready => '待发送',
      EmailOutboxTaskStatus.sending => '发送中',
      EmailOutboxTaskStatus.sent => '已发送',
      EmailOutboxTaskStatus.failed => '失败',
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
    tasks.sort((left, right) => right.createdAt.compareTo(left.createdAt));
    await _storage.write(
      key: _key(task.userId),
      value: jsonEncode(tasks.map((task) => task.toJson()).toList()),
    );
  }
}
