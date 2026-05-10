import 'models/local_message_record.dart';

abstract class LocalMessageStore {
  Future<void> put(LocalMessageRecord record);

  Future<List<LocalMessageRecord>> listByConversation(String conversationId);

  Future<void> clear();
}
