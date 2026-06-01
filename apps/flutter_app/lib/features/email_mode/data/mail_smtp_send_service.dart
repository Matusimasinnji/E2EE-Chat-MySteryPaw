import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'email_account_models.dart';
import 'email_mode_repository.dart';
import 'email_outbox_repository.dart';
import 'mail_package_codec.dart';

class MailSmtpException implements Exception {
  const MailSmtpException(this.message,
      {this.kind = MailSmtpErrorKind.unknown});

  final String message;
  final MailSmtpErrorKind kind;

  @override
  String toString() => message;
}

enum MailSmtpErrorKind {
  authenticationFailed,
  serverUnreachable,
  tlsFailed,
  recipientRejected,
  rateLimited,
  providerRejected,
  unknown,
}

extension MailSmtpErrorKindX on MailSmtpErrorKind {
  String get userMessage {
    return switch (this) {
      MailSmtpErrorKind.authenticationFailed => '认证失败，请检查邮箱账号和授权码。',
      MailSmtpErrorKind.serverUnreachable => '服务器不可达，请检查主机、端口和网络。',
      MailSmtpErrorKind.tlsFailed => 'TLS 连接失败，请检查 SSL/STARTTLS 设置。',
      MailSmtpErrorKind.recipientRejected => '收件人被服务器拒绝。',
      MailSmtpErrorKind.rateLimited => '邮箱服务商频率限制，请稍后重试。',
      MailSmtpErrorKind.providerRejected => '邮箱服务商拒绝发送。',
      MailSmtpErrorKind.unknown => 'SMTP 操作失败。',
    };
  }
}

class MailSmtpSendRequest {
  const MailSmtpSendRequest({
    required this.host,
    required this.port,
    required this.secure,
    required this.username,
    required this.password,
    required this.from,
    required this.to,
    required this.subject,
    required this.body,
  });

  final String host;
  final int port;
  final bool secure;
  final String username;
  final String password;
  final String from;
  final String to;
  final String subject;
  final String body;
}

abstract class MailSmtpTransport {
  Future<void> send(MailSmtpSendRequest request);

  Future<void> checkLogin(MailSmtpSendRequest request);
}

class MailSmtpSendService {
  MailSmtpSendService({
    required EmailModeRepository emailRepository,
    required EmailOutboxRepository outboxRepository,
    MailSmtpTransport? transport,
  })  : _emailRepository = emailRepository,
        _outboxRepository = outboxRepository,
        _transport = transport ?? SocketMailSmtpTransport();

  final EmailModeRepository _emailRepository;
  final EmailOutboxRepository _outboxRepository;
  final MailSmtpTransport _transport;

  Future<void> sendTask({
    required String userId,
    required String taskId,
  }) async {
    final task = await _findTask(userId, taskId);
    if (task.status == EmailOutboxTaskStatus.sending) {
      throw const MailSmtpException('Task is already sending.');
    }
    if (task.status != EmailOutboxTaskStatus.ready &&
        task.status != EmailOutboxTaskStatus.copied &&
        task.status != EmailOutboxTaskStatus.failed) {
      throw const MailSmtpException('Task is not sendable.');
    }
    if (!await _outboxRepository.dependenciesSatisfied(userId, task)) {
      throw const MailSmtpException('请先发送邮箱会话密钥包 keyPackage。');
    }
    if (task.packageRole.priority >
        EmailOutboxPackageRole.keyCrossCheck.priority) {
      final keyPackage = await _outboxRepository.keyPackageFor(userId, task);
      if (keyPackage != null &&
          keyPackage.status != EmailOutboxTaskStatus.sent) {
        throw const MailSmtpException('请先发送邮箱会话密钥包 keyPackage。');
      }
    }
    final account = await _findAccount(userId, task.fromAccountId);
    final credential = await _emailRepository.readCredential(
      account.credentialRef,
    );
    final request = _buildRequest(
      account: account,
      credential: credential,
      toEmail: task.toEmail,
      body: task.mailBody,
    );
    await _outboxRepository.markSending(userId, taskId);
    try {
      await _transport.send(request);
      await _outboxRepository.markSent(userId, taskId);
      await _emailRepository.updateAccountHealth(
        account,
        lastSendSuccessAt: DateTime.now().millisecondsSinceEpoch,
        lastSmtpError: '',
        lastError: '',
      );
    } catch (error) {
      final message = _safeError(error);
      await _outboxRepository.markFailed(userId, taskId, message);
      await _emailRepository.updateAccountHealth(
        account,
        lastSmtpError: message,
        lastError: message,
      );
      throw MailSmtpException(message, kind: _classify(message));
    }
  }

  Future<void> testLogin({
    required EmailAccount account,
  }) async {
    final credential = await _emailRepository.readCredential(
      account.credentialRef,
    );
    final request = _buildRequest(
      account: account,
      credential: credential,
      toEmail: account.emailAddress,
      body: '',
    );
    try {
      await _transport.checkLogin(request);
      await _emailRepository.updateAccountHealth(
        account,
        lastSmtpCheckAt: DateTime.now().millisecondsSinceEpoch,
        lastSmtpError: '',
        lastError: '',
      );
    } catch (error) {
      final message = _safeError(error);
      await _emailRepository.updateAccountHealth(
        account,
        lastSmtpError: message,
        lastError: message,
      );
      throw MailSmtpException(message, kind: _classify(message));
    }
  }

  Future<EmailOutboxTask> _findTask(String userId, String taskId) async {
    final tasks = await _outboxRepository.listTasks(userId);
    for (final task in tasks) {
      if (task.id == taskId) return task;
    }
    throw const MailSmtpException('Task not found.');
  }

  Future<EmailAccount> _findAccount(String userId, String accountId) async {
    final accounts = await _emailRepository.listAccounts(userId);
    for (final account in accounts) {
      if (account.id == accountId) return account;
    }
    throw const MailSmtpException('Mail account not found.');
  }

  MailSmtpSendRequest _buildRequest({
    required EmailAccount account,
    required String? credential,
    required String toEmail,
    required String body,
  }) {
    if (!account.enabled) {
      throw const MailSmtpException('Mail account is disabled.');
    }
    if (!account.role.canSend) {
      throw const MailSmtpException('Mail account cannot send.');
    }
    if (account.smtpHost.trim().isEmpty ||
        account.smtpPort <= 0 ||
        account.smtpPort > 65535) {
      throw const MailSmtpException('SMTP host or port is not configured.');
    }
    if (credential == null || credential.isEmpty) {
      throw const MailSmtpException('Mail account credential is missing.');
    }
    if (!_looksLikeEmail(toEmail)) {
      throw const MailSmtpException('Recipient email is invalid.');
    }
    if (!_looksLikeEmail(account.emailAddress)) {
      throw const MailSmtpException('Sender email is invalid.');
    }
    return MailSmtpSendRequest(
      host: account.smtpHost.trim(),
      port: account.smtpPort,
      secure: account.smtpSecure,
      username: account.emailAddress.trim(),
      password: credential,
      from: account.emailAddress.trim(),
      to: toEmail.trim(),
      subject: MailPackageCodec.subject,
      body: body,
    );
  }

  String _safeError(Object error) {
    final text = error.toString();
    if (text.length <= 240) return text;
    return '${text.substring(0, 240)}...';
  }

  bool _looksLikeEmail(String value) {
    final trimmed = value.trim();
    return trimmed.contains('@') && trimmed.contains('.');
  }

  MailSmtpErrorKind _classify(String error) {
    final text = error.toLowerCase();
    if (text.contains('auth') ||
        text.contains('535') ||
        text.contains('login')) {
      return MailSmtpErrorKind.authenticationFailed;
    }
    if (text.contains('tls') ||
        text.contains('ssl') ||
        text.contains('starttls')) {
      return MailSmtpErrorKind.tlsFailed;
    }
    if (text.contains('recipient') ||
        text.contains('550') ||
        text.contains('rcpt')) {
      return MailSmtpErrorKind.recipientRejected;
    }
    if (text.contains('rate') ||
        text.contains('limit') ||
        text.contains('421')) {
      return MailSmtpErrorKind.rateLimited;
    }
    if (text.contains('socket') ||
        text.contains('timed out') ||
        text.contains('host')) {
      return MailSmtpErrorKind.serverUnreachable;
    }
    if (text.contains('554') || text.contains('rejected')) {
      return MailSmtpErrorKind.providerRejected;
    }
    return MailSmtpErrorKind.unknown;
  }
}

class SocketMailSmtpTransport implements MailSmtpTransport {
  const SocketMailSmtpTransport({this.timeout = const Duration(seconds: 20)});

  final Duration timeout;

  @override
  Future<void> checkLogin(MailSmtpSendRequest request) async {
    final client = await _SmtpClient.connect(request, timeout: timeout);
    try {
      await client.login(request);
      await client.command('QUIT', expected: const {221});
    } finally {
      await client.close();
    }
  }

  @override
  Future<void> send(MailSmtpSendRequest request) async {
    final client = await _SmtpClient.connect(request, timeout: timeout);
    try {
      await client.login(request);
      await client
          .command('MAIL FROM:<${request.from}>', expected: const {250});
      await client
          .command('RCPT TO:<${request.to}>', expected: const {250, 251});
      await client.command('DATA', expected: const {354});
      await client.writeData(_buildMessage(request));
      await client.command('', expected: const {250}, rawAlreadySent: true);
      await client.command('QUIT', expected: const {221});
    } finally {
      await client.close();
    }
  }

  String _buildMessage(MailSmtpSendRequest request) {
    final headers = [
      'From: <${request.from}>',
      'To: <${request.to}>',
      'Subject: ${request.subject}',
      'MIME-Version: 1.0',
      'Content-Type: text/plain; charset=utf-8',
      'Content-Transfer-Encoding: 8bit',
      '',
    ];
    final normalizedBody = request.body
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((line) => line.startsWith('.') ? '.$line' : line)
        .join('\r\n');
    return '${headers.join('\r\n')}$normalizedBody\r\n.';
  }
}

class _SmtpResponse {
  const _SmtpResponse(this.code, this.lines);

  final int code;
  final List<String> lines;
}

class _SmtpClient {
  _SmtpClient._(this._socket, this._lines, this._timeout);

  Socket _socket;
  StreamIterator<String> _lines;
  final Duration _timeout;

  static Future<_SmtpClient> connect(
    MailSmtpSendRequest request, {
    required Duration timeout,
  }) async {
    final socket = request.secure
        ? await SecureSocket.connect(
            request.host,
            request.port,
            timeout: timeout,
          )
        : await Socket.connect(request.host, request.port, timeout: timeout);
    final client = _SmtpClient._(
      socket,
      StreamIterator(utf8.decoder.bind(socket).transform(const LineSplitter())),
      timeout,
    );
    await client._readExpected(const {220});
    await client._ehlo(request.host);
    return client;
  }

  Future<void> login(MailSmtpSendRequest request) async {
    await command('AUTH LOGIN', expected: const {334});
    await command(
      base64Encode(utf8.encode(request.username)),
      expected: const {334},
    );
    await command(
      base64Encode(utf8.encode(request.password)),
      expected: const {235},
    );
  }

  Future<void> _ehlo(String host) async {
    final response = await command('EHLO localhost', expected: const {250});
    final supportsStartTls = response.lines.any(
      (line) => line.toUpperCase().contains('STARTTLS'),
    );
    if (_socket is! SecureSocket && supportsStartTls) {
      await command('STARTTLS', expected: const {220});
      await _lines.cancel();
      _socket = await SecureSocket.secure(_socket, host: host);
      _lines = StreamIterator(
        utf8.decoder.bind(_socket).transform(const LineSplitter()),
      );
      await command('EHLO localhost', expected: const {250});
    }
  }

  Future<_SmtpResponse> command(
    String command, {
    required Set<int> expected,
    bool rawAlreadySent = false,
  }) async {
    if (!rawAlreadySent && command.isNotEmpty) {
      _socket.write('$command\r\n');
    }
    return _readExpected(expected);
  }

  Future<void> writeData(String data) async {
    _socket.write('$data\r\n');
  }

  Future<_SmtpResponse> _readExpected(Set<int> expected) async {
    final response = await _readResponse().timeout(_timeout);
    if (!expected.contains(response.code)) {
      throw MailSmtpException(
          'SMTP error ${response.code}: ${response.lines.join(' ')}');
    }
    return response;
  }

  Future<_SmtpResponse> _readResponse() async {
    final lines = <String>[];
    int? code;
    while (await _lines.moveNext()) {
      final line = _lines.current;
      lines.add(line);
      if (line.length >= 3) {
        code ??= int.tryParse(line.substring(0, 3));
      }
      if (line.length < 4 || line[3] == ' ') break;
    }
    if (code == null) {
      throw const MailSmtpException('SMTP server closed the connection.');
    }
    return _SmtpResponse(code, lines);
  }

  Future<void> close() async {
    await _lines.cancel();
    await _socket.close();
  }
}
