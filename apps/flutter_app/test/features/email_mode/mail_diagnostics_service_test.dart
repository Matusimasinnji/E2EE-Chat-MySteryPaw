import 'package:flutter_app/features/email_mode/data/mail_diagnostics_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('diagnostic errors are mapped to user readable messages', () {
    expect(
      MailDiagnosticsService.humanizeError('535 auth failed'),
      contains('认证失败'),
    );
    expect(
      MailDiagnosticsService.humanizeError('TLS handshake failed'),
      contains('TLS'),
    );
    expect(
      MailDiagnosticsService.humanizeError('socket host unreachable'),
      contains('连接失败'),
    );
    expect(
      MailDiagnosticsService.humanizeError('too many requests rate limit'),
      contains('频率限制'),
    );
  });
}
