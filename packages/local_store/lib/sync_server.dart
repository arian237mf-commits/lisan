import 'dart:convert';
import 'dart:io';
import 'package:learning_core/learning_core.dart';

/// Bind only to loopback behind an authenticated HTTPS gateway. Each lookup
/// must consult current grants, never client-supplied identity fields.
void Function(HttpRequest) syncHandler(Exchange? Function(String) authorize) {
  var start = DateTime.now();
  var requests = 0;
  return (r) async {
    final out = r.response;
    out.headers.set('Cache-Control', 'no-store');
    try {
      if (r.method != 'POST' || r.uri.path != '/v1/sync') {
        out.statusCode = 404;
        return;
      }
      final auth = r.headers.value(HttpHeaders.authorizationHeader);
      if (auth == null || !auth.startsWith('Bearer ') || auth.length > 4096) {
        throw SyncDenied();
      }
      final token = auth.substring(7);
      if (authorize(token) == null) throw SyncDenied();
      if (DateTime.now().difference(start).inSeconds >= 60) {
        start = DateTime.now();
        requests = 0;
      }
      if (++requests > 120) {
        out.statusCode = 429;
        out.headers.set('Retry-After', '60');
        return;
      }
      final bytes = <int>[];
      await for (final chunk in r.timeout(const Duration(seconds: 8))) {
        if (bytes.length + chunk.length > 512 * 1024) {
          out.statusCode = 413;
          return;
        }
        bytes.addAll(chunk);
      }
      final grant = authorize(token);
      if (grant == null) throw SyncDenied();
      final reply = await grant(jsonDecode(utf8.decode(bytes)));
      out.headers.contentType = ContentType.json;
      out.add(utf8.encode(jsonEncode(reply)));
    } on SyncDenied {
      out.statusCode = 401;
    } on LogConflict {
      out.statusCode = 409;
    } on FormatException {
      out.statusCode = 422;
    } on TypeError {
      out.statusCode = 422;
    } catch (_) {
      out.statusCode = 503;
    } finally {
      await out.close();
    }
  };
}
