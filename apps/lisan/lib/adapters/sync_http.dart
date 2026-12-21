import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:learning_core/learning_core.dart';

Exchange syncHttp(Uri uri, String token) {
  if (uri.host.isEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty ||
      uri.path != '/v1/sync' ||
      token.trim().isEmpty ||
      token.contains(RegExp(r'\s')) ||
      !(uri.scheme == 'https' ||
          uri.scheme == 'http' &&
              const ['127.0.0.1', '::1'].contains(uri.host))) {
    throw ArgumentError('invalid sync endpoint or grant');
  }
  return (request) async {
    final client = http.Client();
    try {
      final r = http.Request('POST', uri)
        ..followRedirects = false
        ..headers.addAll({
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        })
        ..bodyBytes = utf8.encode(jsonEncode(request));
      final response = await client.send(r).timeout(const Duration(seconds: 8));
      switch (response.statusCode) {
        case 401:
        case 403:
          throw SyncDenied();
        case 409:
          throw LogConflict();
        case 422:
        case 413:
          throw const FormatException();
        case 429:
          throw SyncRateLimit(
            int.tryParse(response.headers['retry-after'] ?? '') ?? 60,
          );
        case 200:
          break;
        default:
          throw SyncUnavailable();
      }
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 8),
      )) {
        if (bytes.length + chunk.length > 2 * 1024 * 1024) {
          throw const FormatException();
        }
        bytes.addAll(chunk);
      }
      return jsonDecode(utf8.decode(bytes)) as SyncMessage;
    } on TimeoutException {
      throw SyncUnavailable();
    } on http.ClientException {
      throw SyncUnavailable();
    } finally {
      client.close();
    }
  };
}
