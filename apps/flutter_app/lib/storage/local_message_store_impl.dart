import 'local_message_store.dart';
import 'models/local_message_record.dart';

class InMemoryLocalMessageStore implements LocalMessageStore {
  final List<LocalMessageRecord> _records = <LocalMessageRecord>[];

  @override
  Future<void> put(LocalMessageRecord record) async {
    _records.removeWhere((item) => item.id == record.id);
    _records.add(record);
  }

  @override
  Future<List<LocalMessageRecord>> listByConversation(
      String conversationId) async {
    return _records
        .where((item) => item.conversationId == conversationId)
        .toList(growable: false);
  }

  @override
  Future<void> clear() async {
    _records.clear();
  }
}
