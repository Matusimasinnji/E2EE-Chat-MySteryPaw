import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/dio_factory.dart';
import 'attachment_crypto.dart';
import 'attachment_dtos.dart';

final attachmentRepositoryProvider = Provider<AttachmentRepository>((ref) {
  return AttachmentRepository(
    apiClient: ref.watch(apiClientProvider),
    transferClient: Dio(),
  );
});

class AttachmentRepository {
  const AttachmentRepository({
    required ApiClient apiClient,
    required Dio transferClient,
  })  : _apiClient = apiClient,
        _transferClient = transferClient;

  final ApiClient _apiClient;
  final Dio _transferClient;

  Future<CreateUploadResult> createUploadUrl({
    required String conversationId,
    required int byteSize,
    required String mimeHint,
  }) async {
    final response = await _apiClient.postJson(
      '/attachments/create-upload-url',
      body: {
        'conversationId': conversationId,
        'byteSize': byteSize,
        'mimeHint': mimeHint,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法创建附件上传链接');
    }
    final attachment = response.data?['attachment'];
    final upload = response.data?['upload'];
    if (attachment is! Map<String, dynamic> ||
        upload is! Map<String, dynamic>) {
      throw const AppError('附件接口响应格式错误');
    }
    final uploadUrl = upload['uploadUrl']?.toString();
    if (uploadUrl == null || uploadUrl.isEmpty) {
      throw const AppError('服务端未返回附件上传链接');
    }
    return CreateUploadResult(
      attachmentId: attachment['id']?.toString() ?? '',
      conversationId:
          attachment['conversationId']?.toString() ?? conversationId,
      byteSize: int.tryParse(attachment['byteSize'].toString()) ?? byteSize,
      mimeHint: attachment['mimeHint']?.toString() ?? mimeHint,
      uploadUrl: uploadUrl,
    );
  }

  Future<void> uploadEncryptedBytes({
    required String uploadUrl,
    required Uint8List encryptedBytes,
    required String mimeType,
  }) async {
    final response = await _transferClient.put<Object?>(
      uploadUrl,
      data: encryptedBytes,
      options: Options(
        contentType: 'application/octet-stream',
        headers: {'Content-Length': encryptedBytes.length},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw const AppError('附件上传失败');
    }
  }

  Future<void> completeUpload({
    required String conversationId,
    required String attachmentId,
    required String ciphertextSha256,
  }) async {
    final response = await _apiClient.postJson(
      '/attachments/complete',
      body: {
        'conversationId': conversationId,
        'attachmentId': attachmentId,
        'ciphertextSha256': ciphertextSha256,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('附件完成确认失败');
    }
  }

  Future<String> getDownloadUrl({
    required String attachmentId,
  }) async {
    final response =
        await _apiClient.getJson('/attachments/$attachmentId/download-url');
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('无法获取附件下载链接');
    }
    final download = response.data?['download'];
    if (download is! Map<String, dynamic>) {
      throw const AppError('附件下载接口响应格式错误');
    }
    final downloadUrl = download['downloadUrl']?.toString();
    if (downloadUrl == null || downloadUrl.isEmpty) {
      throw const AppError('服务端未返回附件下载链接');
    }
    return downloadUrl;
  }

  Future<Uint8List> downloadEncryptedBytes({
    required String downloadUrl,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    final response = await _transferClient.get<List<int>>(
      downloadUrl,
      options: Options(responseType: ResponseType.bytes),
      onReceiveProgress: onReceiveProgress,
    );
    final bytes = response.data;
    if (bytes == null) {
      throw const AppError('附件下载失败');
    }
    return Uint8List.fromList(bytes);
  }

  Future<AttachmentMessagePayload> sendAttachmentMessage({
    required AttachmentKind kind,
    required String conversationId,
    required Uint8List bytes,
    required String mimeType,
    String? fileName,
    int? width,
    int? height,
  }) async {
    final encrypted = await encryptAttachment(bytes);
    final upload = await createUploadUrl(
      conversationId: conversationId,
      byteSize: encrypted.ciphertext.length,
      mimeHint: _mimeHint(mimeType),
    );
    await uploadEncryptedBytes(
      uploadUrl: upload.uploadUrl,
      encryptedBytes: encrypted.ciphertext,
      mimeType: mimeType,
    );
    await completeUpload(
      conversationId: conversationId,
      attachmentId: upload.attachmentId,
      ciphertextSha256: encrypted.ciphertextSha256,
    );
    return AttachmentMessagePayload(
      type: kind,
      attachmentId: upload.attachmentId,
      fileKey: encrypted.fileKey,
      fileNonce: encrypted.fileNonce,
      ciphertextSha256: encrypted.ciphertextSha256,
      originalSize: encrypted.originalSize,
      paddedSize: encrypted.paddedSize,
      mimeType: mimeType,
      fileName: fileName,
      width: width,
      height: height,
    );
  }

  String _mimeHint(String mimeType) {
    const allowed = {
      'application/octet-stream',
      'image/jpeg',
      'image/png',
      'image/webp',
      'application/pdf',
      'video/mp4',
      'video/quicktime',
      'video/webm',
    };
    return allowed.contains(mimeType) ? mimeType : 'application/octet-stream';
  }
}
