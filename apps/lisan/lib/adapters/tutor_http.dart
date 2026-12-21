import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:learning_core/learning_core.dart';

/// The endpoint is selected by the owner, never by a book or model.
Provider tutorHttp(Uri endpoint, String model, {int maxCost = 0}) {
  final local = const ['127.0.0.1', '::1', 'localhost'].contains(endpoint.host);
  if (endpoint.host.isEmpty ||
      endpoint.hasQuery ||
      endpoint.hasFragment ||
      endpoint.userInfo.isNotEmpty ||
      !(endpoint.scheme == 'https' || local && endpoint.scheme == 'http')) {
    throw ArgumentError('endpoint');
  }
  return Provider(
    endpoint.toString(),
    model,
    remote: !local,
    maxCost: maxCost,
    send: (body) async {
      final rng = Random.secure();
      final client = http.Client();
      final request = http.Request('POST', endpoint)
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(
          jsonEncode({
            ...body,
            'request_id': base64Url.encode(
              List.generate(16, (_) => rng.nextInt(256)),
            ),
          }),
        );
      try {
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 8));
        if (response.statusCode != 200) {
          throw StateError('provider unavailable');
        }
        final bytes = <int>[];
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 2),
        )) {
          if (bytes.length + chunk.length > 32768) {
            throw const FormatException('response too large');
          }
          bytes.addAll(chunk);
        }
        return ModelReply.parse(jsonDecode(utf8.decode(bytes)));
      } finally {
        client.close();
      }
    },
  );
}
