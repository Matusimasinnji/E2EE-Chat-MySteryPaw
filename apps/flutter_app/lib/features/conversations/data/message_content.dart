import 'dart:convert';

class QuotedMessageContent {
  const QuotedMessageContent({
    required this.text,
    this.replyToMessageId,
    this.replyPreview,
  });

  final String text;
  final String? replyToMessageId;
  final String? replyPreview;

  bool get hasReply =>
      replyToMessageId != null &&
      replyToMessageId!.isNotEmpty &&
      replyPreview != null &&
      replyPreview!.isNotEmpty;

  String encode() {
    if (!hasReply) {
      return text;
    }
    return jsonEncode({
      'kind': 'text',
      'text': text,
      'replyTo': {
        'messageId': replyToMessageId,
        'preview': replyPreview,
      },
    });
  }

  static QuotedMessageContent decode(String plaintext) {
    try {
      final decoded = jsonDecode(plaintext);
      if (decoded is Map<String, dynamic> && decoded['kind'] == 'text') {
        final replyTo = decoded['replyTo'];
        return QuotedMessageContent(
          text: decoded['text']?.toString() ?? '',
          replyToMessageId: replyTo is Map<String, dynamic>
              ? replyTo['messageId']?.toString()
              : null,
          replyPreview: replyTo is Map<String, dynamic>
              ? replyTo['preview']?.toString()
              : null,
        );
      }
    } catch (_) {}
    return QuotedMessageContent(text: plaintext);
  }
}
