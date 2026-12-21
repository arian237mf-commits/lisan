import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

const item = StudyItem(
  'letter',
  'demo',
  1,
  'ba',
  'shape',
  'shared',
  'read',
  'recognize',
  1,
  'family',
);
final plan = SessionPlan('s', 'local', 'Asia/Tehran', '0.1', 42, [item]);
StudyEvent event(
  String id,
  int index, {
  String data = '',
  String? parent,
  Outcome outcome = Outcome.fail,
  StudyItem target = item,
}) => StudyEvent(
  id,
  plan.id,
  index,
  DateTime.utc(2026, 1, 5 - index),
  220,
  parent == null ? ActionKind.attempt : ActionKind.supersede,
  Phase.graded,
  index + 1,
  item: target,
  result: outcome,
  parent: parent,
  data: data,
);

void contract(Future<AttemptLog> Function() open) {
  late AttemptLog store;
  setUp(() async {
    store = await open();
    await store.begin(plan);
  });
  tearDown(() async => store.close());
  test('rebuild observations after reopening without collapse', () async {
    final targets = [item];
    for (final index in [4, 5, 7, 8]) {
      final fields = item.toJson();
      fields[0] = 'variant-$index';
      fields[index] = index == 8 ? 2 : 'new';
      targets.add(StudyItem.fromJson(fields));
    }
    await store.begin(
      SessionPlan('variants', 'local', 'Asia/Tehran', '0.1', 3, targets),
    );
    for (final (n, i) in targets.indexed) {
      await store.appendOnce(
        StudyEvent(
          'v$n',
          'variants',
          n,
          DateTime.utc(2026),
          1,
          ActionKind.attempt,
          Phase.graded,
          n,
          item: i,
          result: Outcome.pass,
        ),
      );
    }
    await store.close();
    store = await open();
    final grouped = observations(await store.history(), await store.plans());
    expect(grouped, hasLength(5));
    expect(grouped.values.every((list) => list.length == 1), isTrue);
  });
  test('rollback between event and cursor; reopen and retry once', () async {
    final first = event('a', 0);
    await expectLater(
      store.appendOnce(
        first,
        afterInsert: () => throw StateError('power interruption'),
      ),
      throwsStateError,
    );
    await store.close();
    store = await open();
    expect(await store.history(), isEmpty);
    expect((await store.resume('s')).cursor, 0);
    final writes = await Future.wait([
      store.appendOnce(first),
      store.appendOnce(first),
    ]);
    expect(writes.where((b) => b), hasLength(1));
    await store.close();
    store = await open();
    expect(await store.appendOnce(first), isFalse);
    expect((await store.resume('s')).cursor, 1);
    expect(await store.history(), hasLength(1));
  });
  test(
    'different payload, stale slot, wrong parent or item cannot overwrite',
    () async {
      await store.appendOnce(event('a', 0));
      for (final bad in [
        event('a', 0, data: 'changed'),
        event('b', 0),
        event('c', 1, parent: 'missing'),
        event(
          'd',
          1,
          target: const StudyItem(
            'other',
            'demo',
            1,
            'ba',
            'shape',
            'shared',
            'read',
            'recognize',
            1,
            'family',
          ),
        ),
      ]) {
        await expectLater(store.appendOnce(bad), throwsA(isA<LogConflict>()));
      }
      expect(await store.history(), hasLength(1));
    },
  );
  test(
    'rollback of wall clock keeps logical order, correction counted once',
    () async {
      await store.appendOnce(event('a', 0));
      await store.appendOnce(event('b', 1, parent: 'a', outcome: Outcome.pass));
      await store.appendOnce(
        event('c', 2, parent: 'b', outcome: Outcome.partial),
      );
      await expectLater(
        store.appendOnce(event('d', 3, parent: 'a')),
        throwsA(isA<LogConflict>()),
      );
      final rows = await store.history();
      expect(rows.map((e) => e.id), ['a', 'b', 'c']);
      expect(rows.last.utc.isBefore(rows.first.utc), isTrue);
      expect(effectiveAttempts(rows).single.result, Outcome.partial);
      expect((await store.resume('s')).plan.zone, 'Asia/Tehran');
    },
  );
  test('submitted state survives reopening and late grade is linked', () async {
    final submit = StudyEvent(
      'sub',
      's',
      0,
      DateTime.utc(2026),
      32,
      ActionKind.attempt,
      Phase.submitted,
      0,
      item: item,
      result: Outcome.unknown,
    );
    await store.appendOnce(submit);
    await store.close();
    store = await open();
    final session = await store.resume('s');
    expect(session.last!.id, 'sub');
    expect(session.last!.phase, Phase.submitted);
    await store.appendOnce(
      StudyEvent(
        'grade',
        's',
        1,
        DateTime.utc(2026),
        0,
        ActionKind.grade,
        Phase.graded,
        1,
        item: item,
        result: Outcome.pass,
        parent: 'sub',
      ),
    );
    expect(
      effectiveAttempts(await store.history()).single.result,
      Outcome.pass,
    );
  });
}

void keyTest() {
  test('sense, rubric, direction, register and owner make distinct keys', () {
    final keys = {item.key('a'), item.key('b')};
    for (final index in [4, 5, 7, 8]) {
      final fields = item.toJson();
      fields[index] = index == 8 ? 2 : 'new';
      keys.add(StudyItem.fromJson(fields).key('a'));
    }
    expect(keys, hasLength(6));
  });
}
