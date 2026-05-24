import 'dart:convert';

enum AttachmentKind {
  file('file'),
  image('image'),
  video('video'),
  sticker('sticker');

  const AttachmentKind(this.value);

  final String value;

  static AttachmentKind? fromValue(String value) {
    for (final kind in AttachmentKind.values) {
      if (kind.value == value) return kind;
    }
    return null;
  }
}

class CreateUploadResult {
  const CreateUploadResult({
    required this.attachmentId,
    required this.conversationId,
    required this.byteSize,
    required this.mimeHint,
    required this.uploadUrl,
  });

  final String attachmentId;
  final String conversationId;
  final int byteSize;
  final String mimeHint;
  final String uploadUrl;
}

class AttachmentMessagePayload {
  const AttachmentMessagePayload({
    required this.type,
    required this.attachmentId,
    required this.fileKey,
    required this.fileNonce,
    required this.ciphertextSha256,
    required this.originalSize,
    required this.paddedSize,
    required this.mimeType,
    this.fileName,
    this.width,
    this.height,
  });

  final AttachmentKind type;
  final String attachmentId;
  final String fileKey;
  final String fileNonce;
  final String ciphertextSha256;
  final int originalSize;
  final int paddedSize;
  final String mimeType;
  final String? fileName;
  final int? width;
  final int? height;

  Map<String, Object?> toAttachmentJson() => {
        'type': type.value,
        'attachmentId': attachmentId,
        'fileKey': fileKey,
        'fileNonce': fileNonce,
        'ciphertextSha256': ciphertextSha256,
        'originalSize': originalSize,
        'paddedSize': paddedSize,
        'mimeType': mimeType,
        if (fileName != null && fileName!.isNotEmpty) 'fileName': fileName,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
      };

  Map<String, Object?> toJson() => {
        'kind': 'attachment',
        'attachment': toAttachmentJson(),
      };

  String encodeForMessage() => jsonEncode(toJson());

  static AttachmentMessagePayload? tryDecode(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map<String, dynamic> || decoded['kind'] != 'attachment') {
        return null;
      }
      final attachment = decoded['attachment'];
      if (attachment is! Map<String, dynamic>) return null;
      final type =
          AttachmentKind.fromValue(attachment['type']?.toString() ?? '');
      if (type == null) return null;
      return AttachmentMessagePayload(
        type: type,
        attachmentId: attachment['attachmentId']?.toString() ?? '',
        fileKey: attachment['fileKey']?.toString() ?? '',
        fileNonce: attachment['fileNonce']?.toString() ?? '',
        ciphertextSha256: attachment['ciphertextSha256']?.toString() ?? '',
        originalSize: _asInt(attachment['originalSize']),
        paddedSize: _asInt(attachment['paddedSize']),
        mimeType:
            attachment['mimeType']?.toString() ?? 'application/octet-stream',
        fileName: attachment['fileName']?.toString(),
        width: attachment['width'] == null ? null : _asInt(attachment['width']),
        height:
            attachment['height'] == null ? null : _asInt(attachment['height']),
      );
    } catch (_) {
      return null;
    }
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
