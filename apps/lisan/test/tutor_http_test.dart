import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/adapters/tutor_http.dart';

void main() {
  test(
    'local HTTP contract, cache, private owner, model change and server outage',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final url = Uri.parse('http://127.0.0.1:${server.port}/v1/tutor');
      int calls = 0;
      server.listen((r) async {
        final b = jsonDecode(await utf8.decodeStream(r));
        calls++;
        r.response.write(
          jsonEncode({
            ...b['evidence'][0],
            'input_tokens': 9,
            'output_tokens': 3,
            'cost': 0,
          }),
        );
        await r.response.close();
      });
      final api = Tutor(tutorHttp(url, 'a'));
      const rows = [Citation('s', 'g', 'shared', '1', 'abc', 'a', 0, 1)];
      TutorRequest query(String who) =>
          TutorRequest(who, Role.teacher, 'g', 'L0', 'shared', 'fa', '1');
      for (final who in ['me', 'me', 'other']) {
        expect((await api.respond(query(who), rows)).citation, rows.first);
      }
      expect(calls, 2);
      api.provider = tutorHttp(url, 'b');
      expect((await api.respond(query('me'), rows)).citation, rows.first);
      expect(calls, 3);
      await server.close(force: true);
      api.clear('me');
      expect(
        (await api.respond(query('me'), rows)).state,
        TutorState.unavailable,
      );
      expect(
        () => tutorHttp(Uri.parse('http://example.invalid/v1/tutor'), 'bad'),
        throwsArgumentError,
      );
    },
  );
}
