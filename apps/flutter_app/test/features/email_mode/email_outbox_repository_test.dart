import 'package:flutter_app/features/email_mode/data/email_outbox_repository.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async =>
      _store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
      return;
    }
    _store[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    _store.remove(key);
  }
}

void main() {
  late EmailOutboxRepository repository;

  setUp(() {
    repository = EmailOutboxRepository(
      storage: InMemoryFlutterSecureStorage(),
    );
  });

  EmailOutboxTask task(String id) {
    return EmailOutboxTask(
      id: id,
      userId: 'user_a',
      targetType: EmailOutboxTargetType.contact,
      targetId: 'contact_1',
      toEmail: 'peer@example.com',
      fromAccountId: 'account_1',
      packageId: 'pkg_$id',
      mailBody: 'body',
      status: EmailOutboxTaskStatus.ready,
      createdAt: id == '1' ? 1 : 2,
      updatedAt: id == '1' ? 1 : 2,
      isPlaceholderPackage: false,
      innerPayloadType: 'message',
      conversationId: 'conv_1',
      plaintextPreviewLocalOnly: 'hello',
    );
  }

  test('saveTask and listTasks preserve real package fields', () async {
    await repository.saveTask(task('1'));

    final tasks = await repository.listTasks('user_a');
    expect(tasks, hasLength(1));
    expect(tasks.single.isPlaceholderPackage, isFalse);
    expect(tasks.single.innerPayloadType, 'message');
    expect(tasks.single.conversationId, 'conv_1');
    expect(tasks.single.plaintextPreviewLocalOnly, 'hello');
  });

  test('updateTaskStatus changes task state', () async {
    await repository.saveTask(task('1'));
    await repository.updateTaskStatus(
      'user_a',
      '1',
      EmailOutboxTaskStatus.failed,
      error: 'failed',
    );

    final updated = (await repository.listTasks('user_a')).single;
    expect(updated.status, EmailOutboxTaskStatus.failed);
    expect(updated.error, 'failed');
  });

  test('deleteTask removes one task', () async {
    await repository.saveTask(task('1'));
    await repository.saveTask(task('2'));
    await repository.deleteTask('user_a', '1');

    final tasks = await repository.listTasks('user_a');
    expect(tasks, hasLength(1));
    expect(tasks.single.id, '2');
  });

  test('clearTasks removes all tasks', () async {
    await repository.saveTask(task('1'));
    await repository.saveTask(task('2'));
    await repository.clearTasks('user_a');

    expect(await repository.listTasks('user_a'), isEmpty);
  });
}
