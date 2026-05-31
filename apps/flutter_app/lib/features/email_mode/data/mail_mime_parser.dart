import 'dart:convert';

import 'mail_package_codec.dart';

class MailMimePart {
  const MailMimePart({
    required this.headers,
    required this.body,
    required this.decodedText,
    required this.isAttachment,
    required this.fileName,
  });

  final Map<String, String> headers;
  final String body;
  final String decodedText;
  final bool isAttachment;
  final String? fileName;

  String get contentType => headers['content-type'] ?? 'text/plain';
}

class MailMimeParseResult {
  const MailMimeParseResult({
    required this.parts,
    required this.packageTexts,
  });

  final List<MailMimePart> parts;
  final List<String> packageTexts;
}

class MailMimeParser {
  const MailMimeParser();

  MailMimeParseResult parse(String raw) {
    final parts = <MailMimePart>[];
    _parsePart(raw.replaceAll('\r\n', '\n'), parts);
    final packageTexts = <String>{};
    for (final part in parts) {
      for (final package in extractPackageBlocks(part.decodedText)) {
        packageTexts.add(package);
      }
    }
    if (packageTexts.isEmpty) {
      for (final package in extractPackageBlocks(raw)) {
        packageTexts.add(package);
      }
    }
    return MailMimeParseResult(
      parts: parts,
      packageTexts: packageTexts.toList(growable: false),
    );
  }

  List<String> extractPackageBlocks(String text) {
    final results = <String>[];
    var start = text.indexOf(MailPackageCodec.beginMarker);
    while (start >= 0) {
      final end = text.indexOf(MailPackageCodec.endMarker, start);
      if (end < 0) break;
      final blockEnd = end + MailPackageCodec.endMarker.length;
      results.add(text.substring(start, blockEnd));
      start = text.indexOf(MailPackageCodec.beginMarker, blockEnd);
    }
    return results;
  }

  void _parsePart(String raw, List<MailMimePart> output) {
    final split = _splitHeaders(raw);
    final headers = split.$1;
    final body = split.$2;
    final contentType = headers['content-type'] ?? 'text/plain';
    final boundary = _parameter(contentType, 'boundary');
    if (contentType.toLowerCase().startsWith('multipart/') &&
        boundary != null &&
        boundary.isNotEmpty) {
      for (final child in _splitMultipart(body, boundary)) {
        _parsePart(child, output);
      }
      return;
    }

    final transferEncoding =
        (headers['content-transfer-encoding'] ?? '').toLowerCase();
    final charset = _parameter(contentType, 'charset') ?? 'utf-8';
    final decodedBytes = _decodeTransfer(body.trim(), transferEncoding);
    var decodedText = _decodeCharset(decodedBytes, charset);
    if (contentType.toLowerCase().contains('text/html')) {
      decodedText = _htmlToText(decodedText);
    }
    output.add(MailMimePart(
      headers: headers,
      body: body,
      decodedText: decodedText,
      isAttachment:
          (headers['content-disposition'] ?? '').toLowerCase().contains(
                    'attachment',
                  ) ||
              _parameter(contentType, 'name') != null,
      fileName: _parameter(headers['content-disposition'] ?? '', 'filename') ??
          _parameter(contentType, 'name'),
    ));
  }

  (Map<String, String>, String) _splitHeaders(String raw) {
    final separator = raw.indexOf('\n\n');
    if (separator < 0) return (const {}, raw);
    final headerText = raw.substring(0, separator);
    final body = raw.substring(separator + 2);
    final headers = <String, String>{};
    String? current;
    for (final line in headerText.split('\n')) {
      if ((line.startsWith(' ') || line.startsWith('\t')) && current != null) {
        headers[current] = '${headers[current]} ${line.trim()}';
        continue;
      }
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      current = line.substring(0, colon).trim().toLowerCase();
      headers[current] = _decodeMimeHeader(line.substring(colon + 1).trim());
    }
    return (headers, body);
  }

  List<String> _splitMultipart(String body, String boundary) {
    final marker = '--$boundary';
    final result = <String>[];
    for (final section in body.split(marker).skip(1)) {
      if (section.startsWith('--')) break;
      result.add(section.replaceFirst(RegExp(r'^\n'), ''));
    }
    return result;
  }

  List<int> _decodeTransfer(String body, String transferEncoding) {
    final compact = body.replaceAll('\n', '').replaceAll('\r', '');
    if (transferEncoding == 'base64') {
      return base64Decode(base64.normalize(compact));
    }
    if (transferEncoding == 'quoted-printable') {
      return _decodeQuotedPrintable(body);
    }
    return latin1.encode(body);
  }

  List<int> _decodeQuotedPrintable(String input) {
    final normalized = input.replaceAll(RegExp(r'=\r?\n'), '');
    final bytes = <int>[];
    for (var i = 0; i < normalized.length; i += 1) {
      final char = normalized.codeUnitAt(i);
      if (char == 0x3d && i + 2 < normalized.length) {
        final hex = normalized.substring(i + 1, i + 3);
        final value = int.tryParse(hex, radix: 16);
        if (value != null) {
          bytes.add(value);
          i += 2;
          continue;
        }
      }
      bytes.add(char);
    }
    return bytes;
  }

  String _decodeCharset(List<int> bytes, String charset) {
    final normalized = charset.toLowerCase().replaceAll('"', '').trim();
    if (normalized == 'iso-8859-1' || normalized == 'latin1') {
      return latin1.decode(bytes, allowInvalid: true);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  String _decodeMimeHeader(String value) {
    return value.replaceAllMapped(
      RegExp(r'=\?([^?]+)\?([bBqQ])\?([^?]+)\?='),
      (match) {
        final charset = match.group(1) ?? 'utf-8';
        final encoding = match.group(2)?.toLowerCase();
        final data = match.group(3) ?? '';
        final bytes = encoding == 'b'
            ? base64Decode(base64.normalize(data))
            : _decodeQuotedPrintable(data.replaceAll('_', ' '));
        return _decodeCharset(bytes, charset);
      },
    );
  }

  String? _parameter(String header, String name) {
    final pattern = RegExp('$name="?([^";]+)"?', caseSensitive: false);
    return pattern.firstMatch(header)?.group(1)?.trim();
  }

  String _htmlToText(String html) {
    return html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'[ \t]+'), ' ');
  }
}
