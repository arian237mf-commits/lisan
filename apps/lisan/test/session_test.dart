import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/app/practice.dart';
import 'package:lisan/app/demo.dart';

void main() {
  late MemoryLog store;
  late DateTime clock;
  Future<Practice> launch() async {
    final p = Practice(store, MemoryBudget(), () => clock, source: demoJson);
    await p.open();
    return p;
  }

  setUp(() {
    store = MemoryLog();
    clock = DateTime.utc(2026, 3);
  });

  test('six distinct gradual activities end in a durable summary', () async {
    final p = await launch();
    expect(
      p.lessons.map((l) => l.id).toSet(),
      hasLength(greaterThanOrEqualTo(6)),
    );
    await p.save('start');
    for (var i = 0; i < p.lessons.length; i++) {
      if (p.state['screen'] == 'teach') await p.save('ready');
      expect(p.index, i);
      await p.save('answer', choice: p.key.accepted.single);
      await p.save(i == p.lessons.length - 1 ? 'finish' : 'next');
    }
    final reopened = await launch();
    expect(reopened.state['screen'], 'summary');
    expect(reopened.session!.phase, Phase.completed);
    expect(
      (await store.history()).where((e) => e.result != null),
      hasLength(reopened.lessons.length),
    );
    await reopened.save('revisit');
    expect(reopened.helped, isTrue);
    await reopened.save('answer', choice: 'b');
    await reopened.save('finish');
    expect(reopened.count('independent'), 3);
    expect(reopened.count('assisted') + reopened.count('related'), 3);
    expect(reopened.count('related'), 3);
    expect(reopened.count('assisted'), 0);
    final scores = Mastery.replay(await store.history(), await store.plans());
    expect(scores.values.expand((v) => v.accepted), hasLength(3));
    expect(reopened.session!.phase, Phase.completed);
  });

  test(
    'independent families stay independent through switch and pause',
    () async {
      final p = await launch();
      await p.save('start');
      await p.save('hint');
      await p.save('switch');
      expect(p.helped, isTrue);
      await p.save('pause');
      final next = await launch();
      await next.save('start');
      await next.save('switch');
      expect(next.helped, isFalse);
    },
  );

  test(
    'due boundary and completing one review keep other due items visible',
    () async {
      final p = await launch();
      await p.save('start');
      await p.save('answer', choice: 'a');
      await p.save('switch');
      await p.save('switch');
      if (p.state['screen'] == 'teach') await p.save('ready');
      await p.save('answer', choice: p.key.accepted.single);
      clock = clock.add(
        const Duration(days: 1) - const Duration(milliseconds: 1),
      );
      await p.refresh();
      expect(p.dueIndex, isNull);
      clock = clock.add(const Duration(milliseconds: 1));
      await p.refresh();
      expect(p.dueIndex, 0);
      await p.beginReview();
      await p.save('answer', choice: 'a');
      await p.save('finish');
      await p.refresh();
      expect(p.dueIndex, 2);
      expect((await launch()).dueIndex, 2);
    },
  );

  test('unknown is unassessed, not a wrong answer', () async {
    final p = await launch();
    await p.save('start');
    await p.save('answer', choice: '?');
    expect((await store.history()).last.result, Outcome.unknown);
    expect(jsonDecode((await store.history()).last.data)['answer'], '?');
  });
}
