import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/platform/platform_info.dart';
import 'mailbox_settings.dart';

class MailboxConnectionResult {
  const MailboxConnectionResult({
    required this.smtpOk,
    required this.imapOk,
    this.smtpMessage,
    this.imapMessage,
  });

  final bool smtpOk;
  final bool imapOk;
  final String? smtpMessage;
  final String? imapMessage;

  bool get ok => smtpOk && imapOk;
}

class MailboxMessage {
  const MailboxMessage({
    required this.id,
    required this.accountId,
    required this.accountEmail,
    required this.from,
    required this.to,
    required this.subject,
    required this.body,
    this.htmlBody,
    required this.date,
    required this.isMine,
    this.attachments = const [],
  });

  final String id;
  final String accountId;
  final String accountEmail;
  final String from;
  final String to;
  final String subject;
  final String body;
  final String? htmlBody;
  final DateTime date;
  final bool isMine;
  final List<MailboxAttachment> attachments;

  factory MailboxMessage.fromJson(Map<String, dynamic> json) {
    final attachments = json['attachments'];
    return MailboxMessage(
      id: json['id']?.toString() ?? '',
      accountId: json['accountId']?.toString() ?? '',
      accountEmail: json['accountEmail']?.toString() ?? '',
      from: json['from']?.toString() ?? '',
      to: json['to']?.toString() ?? '',
      subject: json['subject']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      htmlBody: json['htmlBody']?.toString(),
      date: DateTime.tryParse(json['date']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isMine: json['isMine'] == true,
      attachments: attachments is List
          ? attachments
              .whereType<Map<String, dynamic>>()
              .map(MailboxAttachment.fromJson)
              .toList(growable: false)
          : const [],
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'accountId': accountId,
        'accountEmail': accountEmail,
        'from': from,
        'to': to,
        'subject': subject,
        'body': body,
        'htmlBody': htmlBody,
        'date': date.toUtc().toIso8601String(),
        'isMine': isMine,
        'attachments': attachments.map((item) => item.toJson()).toList(),
      };
}

class MailboxAttachment {
  const MailboxAttachment({
    required this.fileName,
    required this.contentType,
    required this.bytes,
  });

  final String fileName;
  final String contentType;
  final List<int> bytes;

  factory MailboxAttachment.fromJson(Map<String, dynamic> json) {
    return MailboxAttachment(
      fileName: json['fileName']?.toString() ?? '',
      contentType: json['contentType']?.toString() ?? '',
      bytes: base64Decode(json['bytes']?.toString() ?? ''),
    );
  }

  Map<String, Object?> toJson() => {
        'fileName': fileName,
        'contentType': contentType,
        'bytes': base64Encode(bytes),
      };
}

bool mailboxMessageContainsEncryptedPackage(MailboxMessage message) {
  if (message.attachments.any((attachment) =>
      attachment.fileName.endsWith('.e2eepkg') ||
      attachment.contentType == 'application/vnd.e2ee.mail-package+json')) {
    return true;
  }
  final text = '${message.subject}\n${message.body}'.toLowerCase();
  const markers = [
    '-----begin e2ee mail package-----',
    '-----begin encrypted mail package-----',
    'begin e2ee mail package',
    'e2ee-mail-package',
    'encrypted mail package',
    'mailpackageenvelope',
    '"mailpackage"',
    '"encryptedpackage"',
    '加密包',
  ];
  return markers.any(text.contains);
}

class MailboxTransport {
  const MailboxTransport();

  Future<MailboxConnectionResult> testConnection(MailboxAccount account) async {
    if (PlatformInfo.isWeb) {
      return const MailboxConnectionResult(
        smtpOk: false,
        imapOk: false,
        smtpMessage: '网页版不支持直接 SMTP 连接',
        imapMessage: '网页版不支持直接 IMAP 连接',
      );
    }
    var smtpOk = false;
    var imapOk = false;
    String? smtpMessage;
    String? imapMessage;
    try {
      await _SmtpSession(account).loginOnly();
      smtpOk = true;
    } catch (error) {
      smtpMessage = error.toString();
    }
    try {
      await _ImapSession(account).loginOnly();
      imapOk = true;
    } catch (error) {
      imapMessage = error.toString();
    }
    return MailboxConnectionResult(
      smtpOk: smtpOk,
      imapOk: imapOk,
      smtpMessage: smtpMessage,
      imapMessage: imapMessage,
    );
  }

  Future<void> send({
    required MailboxAccount account,
    required String to,
    required String subject,
    required String body,
    MailboxAttachment? attachment,
  }) async {
    if (PlatformInfo.isWeb) {
      throw const MailboxTransportException('网页版不支持直接发送 SMTP 邮件');
    }
    await _SmtpSession(account)
        .send(to: to, subject: subject, body: body, attachment: attachment);
  }

  Future<List<MailboxMessage>> fetchRecent(
    MailboxAccount account, {
    int limit = 50,
  }) async {
    if (PlatformInfo.isWeb) {
      throw const MailboxTransportException('网页版不支持直接接收 IMAP 邮件');
    }
    return _ImapSession(account).fetchRecent(limit: limit);
  }

  Future<List<MailboxMessage>> fetchRecentForAccounts(
    List<MailboxAccount> accounts, {
    int limitPerAccount = 50,
  }) async {
    final all = <MailboxMessage>[];
    for (final account in accounts) {
      all.addAll(await fetchRecent(account, limit: limitPerAccount));
    }
    all.sort((a, b) => b.date.compareTo(a.date));
    return all;
  }
}

class MailboxTransportException implements Exception {
  const MailboxTransportException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class _LineSession {
  Socket? _socket;
  StreamIterator<List<int>>? _iterator;
  var _buffer = <int>[];

  Future<void> connect({
    required String host,
    required int port,
    required MailSocketMode mode,
  }) async {
    final socket = mode == MailSocketMode.ssl
        ? await SecureSocket.connect(host, port, timeout: _timeout)
        : await Socket.connect(host, port, timeout: _timeout);
    _socket = socket;
    _iterator = StreamIterator(socket);
  }

  Duration get _timeout => const Duration(seconds: 20);

  Future<void> upgradeTls(String host) async {
    final oldSocket = _socket;
    if (oldSocket == null) throw const MailboxTransportException('连接未建立');
    final secure = await SecureSocket.secure(
      oldSocket,
      host: host,
      supportedProtocols: const [],
    );
    _socket = secure;
    _iterator = StreamIterator(secure);
    _buffer = [];
  }

  Future<String> readLine() async {
    final iterator = _iterator;
    if (iterator == null) throw const MailboxTransportException('连接未建立');
    while (true) {
      final newline = _buffer.indexOf(10);
      if (newline >= 0) {
        final lineBytes = _buffer.sublist(0, newline);
        _buffer = _buffer.sublist(newline + 1);
        if (lineBytes.isNotEmpty && lineBytes.last == 13) {
          lineBytes.removeLast();
        }
        return utf8.decode(lineBytes, allowMalformed: true);
      }
      if (!await iterator.moveNext()) {
        throw const MailboxTransportException('连接已关闭');
      }
      _buffer.addAll(iterator.current);
    }
  }

  void writeLine(String line) {
    final socket = _socket;
    if (socket == null) throw const MailboxTransportException('连接未建立');
    socket.add(utf8.encode('$line\r\n'));
  }

  Future<void> close() async {
    await _socket?.close();
  }
}

class _SmtpSession extends _LineSession {
  _SmtpSession(this.account);

  final MailboxAccount account;

  Future<void> loginOnly() async {
    try {
      await _connectAndAuth();
      writeLine('QUIT');
    } finally {
      await close();
    }
  }

  Future<void> send({
    required String to,
    required String subject,
    required String body,
    MailboxAttachment? attachment,
  }) async {
    try {
      await _connectAndAuth();
      await _expectCommand('MAIL FROM:<${account.emailAddress}>', '250');
      await _expectCommand('RCPT TO:<$to>', '250');
      await _expectCommand('DATA', '354');
      final message = _buildMessage(
        to: to,
        subject: subject,
        body: body,
        attachment: attachment,
      );
      for (final line in const LineSplitter().convert(message)) {
        writeLine(line.startsWith('.') ? '.$line' : line);
      }
      writeLine('.');
      await _expectCode('250');
      writeLine('QUIT');
    } finally {
      await close();
    }
  }

  Future<void> _connectAndAuth() async {
    await connect(
      host: account.smtpHost,
      port: account.smtpPort,
      mode: account.smtpSocketMode,
    );
    await _expectCode('220');
    await _expectCommand('EHLO localhost', '250');
    if (account.smtpSocketMode == MailSocketMode.startTls) {
      await _expectCommand('STARTTLS', '220');
      await upgradeTls(account.smtpHost);
      await _expectCommand('EHLO localhost', '250');
    }
    await _authLogin();
  }

  Future<void> _authLogin() async {
    await _expectCommand('AUTH LOGIN', '334');
    await _expectCommand(
        base64Encode(utf8.encode(account.emailAddress)), '334');
    await _expectCommand(base64Encode(utf8.encode(account.password)), '235');
  }

  Future<void> _expectCommand(String command, String code) async {
    writeLine(command);
    await _expectCode(code);
  }

  Future<List<String>> _expectCode(String code) async {
    final lines = <String>[];
    while (true) {
      final line = await readLine();
      lines.add(line);
      if (line.length >= 4 && line.startsWith(code) && line[3] == ' ') {
        return lines;
      }
      if (line.length >= 4 && RegExp(r'^\d{3} ').hasMatch(line)) {
        throw MailboxTransportException(line);
      }
      if (line.length < 4 || !line.startsWith(code)) {
        throw MailboxTransportException(line);
      }
    }
  }

  String _buildMessage({
    required String to,
    required String subject,
    required String body,
    MailboxAttachment? attachment,
  }) {
    final now = HttpDate.format(DateTime.now().toUtc());
    final messageId =
        '<${DateTime.now().microsecondsSinceEpoch}.${account.emailAddress}>';
    final encodedSubject = _encodeHeader(subject);
    if (attachment == null) {
      return [
        'From: <${account.emailAddress}>',
        'To: <$to>',
        'Subject: $encodedSubject',
        'Date: $now',
        'Message-ID: $messageId',
        'MIME-Version: 1.0',
        'Content-Type: text/plain; charset=utf-8',
        'Content-Transfer-Encoding: 8bit',
        '',
        body,
      ].join('\r\n');
    }
    final boundary = 'mp_${DateTime.now().microsecondsSinceEpoch}';
    final encodedName = _encodeHeader(attachment.fileName);
    final encodedAttachment = base64Encode(attachment.bytes);
    final attachmentLines = RegExp('.{1,76}')
        .allMatches(encodedAttachment)
        .map((match) => match.group(0)!)
        .toList();
    return [
      'From: <${account.emailAddress}>',
      'To: <$to>',
      'Subject: $encodedSubject',
      'Date: $now',
      'Message-ID: $messageId',
      'MIME-Version: 1.0',
      'Content-Type: multipart/mixed; boundary="$boundary"',
      '',
      '--$boundary',
      'Content-Type: text/plain; charset=utf-8',
      'Content-Transfer-Encoding: 8bit',
      '',
      body,
      '--$boundary',
      'Content-Type: ${attachment.contentType}; name="$encodedName"',
      'Content-Disposition: attachment; filename="$encodedName"',
      'Content-Transfer-Encoding: base64',
      '',
      ...attachmentLines,
      '--$boundary--',
    ].join('\r\n');
  }

  String _encodeHeader(String value) {
    if (RegExp(r'^[\x20-\x7E]*$').hasMatch(value)) return value;
    return '=?UTF-8?B?${base64Encode(utf8.encode(value))}?=';
  }
}

class _ImapSession extends _LineSession {
  _ImapSession(this.account);

  final MailboxAccount account;
  var _tag = 0;

  Future<void> loginOnly() async {
    try {
      await _connectAndLogin();
      await _commandOk('LOGOUT');
    } finally {
      await close();
    }
  }

  Future<List<MailboxMessage>> fetchRecent({int limit = 50}) async {
    try {
      await _connectAndLogin();
      await _commandOk('SELECT INBOX');
      final searchLines = await _commandOk('UID SEARCH ALL');
      final allIds = _parseSearchIds(searchLines);
      final start = allIds.length > limit ? allIds.length - limit : 0;
      final ids = allIds.sublist(start);
      final messages = <MailboxMessage>[];
      for (final uid in ids) {
        final lines = await _commandOk('UID FETCH $uid BODY.PEEK[]');
        final raw = lines.join('\n');
        messages.add(_parseMessage(uid, raw));
      }
      await _commandOk('LOGOUT');
      return messages.reversed.toList(growable: false);
    } finally {
      await close();
    }
  }

  Future<void> _connectAndLogin() async {
    await connect(
      host: account.imapHost,
      port: account.imapPort,
      mode: account.imapSocketMode,
    );
    final greeting = await readLine();
    if (!greeting.contains('OK')) throw MailboxTransportException(greeting);
    if (account.imapSocketMode == MailSocketMode.startTls) {
      await _commandOk('STARTTLS');
      await upgradeTls(account.imapHost);
    }
    await _commandOk(
      'LOGIN ${_quote(account.emailAddress)} ${_quote(account.password)}',
    );
  }

  Future<List<String>> _commandOk(String command) async {
    final tag = 'A${(++_tag).toString().padLeft(4, '0')}';
    writeLine('$tag $command');
    final lines = <String>[];
    while (true) {
      final line = await readLine();
      lines.add(line);
      if (line.startsWith('$tag OK')) return lines;
      if (line.startsWith('$tag NO') || line.startsWith('$tag BAD')) {
        throw MailboxTransportException(line);
      }
    }
  }

  List<String> _parseSearchIds(List<String> lines) {
    for (final line in lines) {
      if (line.startsWith('* SEARCH')) {
        return line
            .substring(8)
            .trim()
            .split(RegExp(r'\s+'))
            .where((item) => item.isNotEmpty)
            .toList(growable: false);
      }
    }
    return const [];
  }

  MailboxMessage _parseMessage(String uid, String raw) {
    final from = _header(raw, 'From') ?? '未知发件人';
    final to = _header(raw, 'To') ?? account.emailAddress;
    final subject = _decodeHeader(_header(raw, 'Subject') ?? '(无主题)');
    final dateHeader = _header(raw, 'Date');
    final date = _parseDate(dateHeader);
    final body = _body(raw);
    final htmlBody = _htmlBody(raw);
    return MailboxMessage(
      id: uid,
      accountId: account.id,
      accountEmail: account.emailAddress,
      from: from,
      to: to,
      subject: subject,
      body: body,
      htmlBody: htmlBody,
      date: date,
      isMine: from.toLowerCase().contains(account.emailAddress.toLowerCase()),
      attachments: _attachments(raw),
    );
  }

  String? _header(String raw, String name) {
    final match = RegExp(
      '^$name:\\s*(.+)\$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(raw);
    return match?.group(1)?.trim();
  }

  DateTime _parseDate(String? value) {
    if (value == null || value.isEmpty) return DateTime.now();
    try {
      return HttpDate.parse(value);
    } catch (_) {
      return DateTime.now();
    }
  }

  String _body(String raw) {
    final marker = raw.contains('\r\n\r\n') ? '\r\n\r\n' : '\n\n';
    final index = raw.indexOf(marker);
    if (index < 0) return '';
    return raw.substring(index + marker.length).trim();
  }

  String? _htmlBody(String raw) {
    final lower = raw.toLowerCase();
    if (!lower.contains('content-type: text/html')) return null;
    final boundary = RegExp(r'boundary="?([^"\r\n;]+)"?', caseSensitive: false)
        .firstMatch(raw)
        ?.group(1);
    final parts = boundary == null ? <String>[raw] : raw.split('--$boundary');
    for (final part in parts) {
      if (!part.toLowerCase().contains('content-type: text/html')) continue;
      final marker = part.contains('\r\n\r\n') ? '\r\n\r\n' : '\n\n';
      final bodyIndex = part.indexOf(marker);
      if (bodyIndex < 0) continue;
      var body = part.substring(bodyIndex + marker.length).trim();
      final encoding = RegExp(
            r'content-transfer-encoding:\s*([^\r\n]+)',
            caseSensitive: false,
          ).firstMatch(part)?.group(1)?.trim().toLowerCase() ??
          '';
      if (encoding == 'base64') {
        try {
          body = utf8.decode(base64Decode(body.replaceAll(RegExp(r'\s+'), '')),
              allowMalformed: true);
        } catch (_) {}
      } else if (encoding == 'quoted-printable') {
        body = _decodeQuotedPrintable(body);
      }
      return body;
    }
    return null;
  }

  String _decodeQuotedPrintable(String value) {
    final compact = value.replaceAll(RegExp(r'=\r?\n'), '');
    final bytes = <int>[];
    for (var i = 0; i < compact.length; i++) {
      if (compact[i] == '=' && i + 2 < compact.length) {
        final hex = compact.substring(i + 1, i + 3);
        final byte = int.tryParse(hex, radix: 16);
        if (byte != null) {
          bytes.add(byte);
          i += 2;
          continue;
        }
      }
      bytes.add(compact.codeUnitAt(i));
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  List<MailboxAttachment> _attachments(String raw) {
    final boundary = RegExp(r'boundary="?([^"\r\n;]+)"?', caseSensitive: false)
        .firstMatch(raw)
        ?.group(1);
    if (boundary == null || boundary.isEmpty) return const [];
    final parts = raw.split('--$boundary');
    final attachments = <MailboxAttachment>[];
    for (final part in parts) {
      if (!part.toLowerCase().contains('content-disposition: attachment')) {
        continue;
      }
      final fileName = RegExp(
            r'filename="?([^"\r\n;]+)"?',
            caseSensitive: false,
          ).firstMatch(part)?.group(1) ??
          'attachment.bin';
      final contentType = RegExp(
            r'content-type:\s*([^;\r\n]+)',
            caseSensitive: false,
          ).firstMatch(part)?.group(1)?.trim() ??
          'application/octet-stream';
      final marker = part.contains('\r\n\r\n') ? '\r\n\r\n' : '\n\n';
      final bodyIndex = part.indexOf(marker);
      if (bodyIndex < 0) continue;
      final encoded = part
          .substring(bodyIndex + marker.length)
          .replaceAll(RegExp(r'\s+'), '');
      try {
        attachments.add(
          MailboxAttachment(
            fileName: _decodeHeader(fileName),
            contentType: contentType,
            bytes: base64Decode(encoded),
          ),
        );
      } catch (_) {}
    }
    return attachments;
  }

  String _decodeHeader(String value) {
    final match = RegExp(r'=\?UTF-8\?B\?(.+?)\?=', caseSensitive: false)
        .firstMatch(value);
    if (match == null) return value;
    try {
      return utf8.decode(base64Decode(match.group(1)!));
    } catch (_) {
      return value;
    }
  }

  String _quote(String value) {
    final escaped = value.replaceAll('\\', '\\\\').replaceAll('"', r'\"');
    return '"$escaped"';
  }
}
