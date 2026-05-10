import '../errors/app_error.dart';

class ApiEnvelope<T> {
  const ApiEnvelope.success(this.data)
      : error = null,
        ok = true;

  const ApiEnvelope.failure(this.error)
      : data = null,
        ok = false;

  final bool ok;
  final T? data;
  final ApiError? error;
}

class ApiError {
  const ApiError({
    required this.code,
    required this.message,
    required this.requestId,
  });

  final String code;
  final String message;
  final String requestId;

  AppError toAppError() => AppError(message, code: code);
}
