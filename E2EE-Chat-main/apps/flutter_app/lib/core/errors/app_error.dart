class AppError implements Exception {
  const AppError(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

class E2EENotReadyError extends AppError {
  const E2EENotReadyError()
      : super('E2EE 尚未完成，当前操作已安全停止。', code: 'E2EE_NOT_READY');
}
