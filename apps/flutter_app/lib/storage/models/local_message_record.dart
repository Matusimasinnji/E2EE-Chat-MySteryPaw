class LocalMessageRecord {
  const LocalMessageRecord({
    required this.id,
    required this.conversationId,
    required this.ciphertext,
    required this.nonce,
    required this.headerJson,
    required this.createdAt,
  });

  final String id;
  final String conversationId;
  final String ciphertext;
  final String nonce;
  final String headerJson;
  final DateTime createdAt;
}
