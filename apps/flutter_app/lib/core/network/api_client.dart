import 'package:dio/dio.dart';

import '../errors/app_error.dart';
import 'api_response.dart';

abstract class ApiClient {
  Future<ApiEnvelope<Map<String, dynamic>>> getJson(String path);

  Future<ApiEnvelope<Map<String, dynamic>>> postJson(
    String path, {
    Map<String, dynamic>? body,
  });

  Future<ApiEnvelope<Map<String, dynamic>>> patchJson(
    String path, {
    Map<String, dynamic>? body,
  });

  Future<ApiEnvelope<Map<String, dynamic>>> deleteJson(
    String path, {
    Map<String, dynamic>? body,
  });
}

class DioApiClient implements ApiClient {
  DioApiClient(this._dio, {void Function()? onUnauthorized})
      : _onUnauthorized = onUnauthorized;

  final Dio _dio;
  final void Function()? _onUnauthorized;

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> getJson(String path) async {
    return _send(() => _dio.get<Object?>(path));
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> postJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return _send(() => _dio.post<Object?>(path, data: body ?? const {}));
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> patchJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return _send(() => _dio.patch<Object?>(path, data: body ?? const {}));
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> deleteJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return _send(() => _dio.delete<Object?>(path, data: body ?? const {}));
  }

  Future<ApiEnvelope<Map<String, dynamic>>> _send(
    Future<Response<Object?>> Function() request,
  ) async {
    try {
      final response = await request();
      if (response.statusCode == 401) {
        _onUnauthorized?.call();
      }
      if ((response.statusCode ?? 0) >= 500) {
        throw const AppError('服务器暂时不可用');
      }
      return _parseEnvelope(response.data);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        _onUnauthorized?.call();
      }
      if ((error.response?.statusCode ?? 0) >= 500) {
        throw const AppError('服务器暂时不可用');
      }
      if (error.response?.data != null) {
        return _parseEnvelope(error.response?.data);
      }
      throw const AppError('网络连接失败，请检查网络或 API 地址');
    } on AppError {
      rethrow;
    } catch (_) {
      throw const AppError('网络连接失败，请检查网络或 API 地址');
    }
  }

  ApiEnvelope<Map<String, dynamic>> _parseEnvelope(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      throw const AppError('服务器响应格式错误');
    }

    if (raw['ok'] == true) {
      final data = raw['data'];
      if (data is Map<String, dynamic>) {
        return ApiEnvelope.success(data);
      }
      return const ApiEnvelope.success(<String, dynamic>{});
    }

    final error = raw['error'];
    if (error is Map<String, dynamic>) {
      return ApiEnvelope.failure(
        ApiError(
          code: error['code']?.toString() ?? 'UNKNOWN_ERROR',
          message: error['message']?.toString() ?? '请求失败',
          requestId: error['requestId']?.toString() ?? 'unknown',
        ),
      );
    }

    throw const AppError('服务器暂时不可用');
  }
}
