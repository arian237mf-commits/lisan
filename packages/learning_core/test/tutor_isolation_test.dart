import 'dart:async';
import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

void main() {
  const req = TutorRequest(
    'owner',
    Role.teacher,
    'task',
    'L0',
    'shared',
    'fa',
    '1',
  );
  const answer = ModelReply('s', 'a', 0, 1, 1, 1, 0);
  const original = Citation('s', 'task', 'shared', '1', 'a OLD', 'a', 0, 1);
  const updated = Citation('s', 'task', 'shared', '1', 'a NEW', 'a', 0, 1);
  test(
    'same span at a replaced source never exposes a stale source through the cache',
    () async {
      final api = Tutor(Provider('p', 'm', send: (_) async => answer));
      expect((await api.respond(req, [original])).citation, original);
      expect((await api.respond(req, [updated])).citation, updated);
    },
  );
  test(
    'delivery after clearing the owner or changing provider is discarded',
    () async {
      for (final remove in [true, false]) {
        final gate = Completer<ModelReply>();
        final api = Tutor(Provider('old', 'm', send: (_) => gate.future));
        final pending = api.respond(req, [original]);
        if (remove) {
          api.clear('owner');
        } else {
          api.provider = Provider('new', 'm', send: (_) async => answer);
        }
        gate.complete(answer);
        expect((await pending).citation, isNull);
        expect(api.usage.single.charged, 0);
      }
    },
  );
  test(
    'remote grant alone never includes conversation summaries or a shared hypothesis',
    () async {
      final sent = <Map<String, Object>>[];
      final api = Tutor(
        Provider(
          'p',
          'm',
          remote: true,
          send: (q) async {
            sent.add(q);
            return answer;
          },
        ),
      );
      api.remember('owner', Role.teacher, 'sensitive');
      api.handoff('owner', (
        concept: 'k',
        summary: 'private',
        register: 'shared',
        confidence: 0.2,
      ));
      await api.respond(req, [original], consent: true);
      expect(sent.single['turns'], isEmpty);
      expect(sent.single.containsKey('hypothesis'), isFalse);
      await api.respond(req, [original], consent: true, history: true);
      expect(sent.last['turns'], ['sensitive']);
    },
  );
}
