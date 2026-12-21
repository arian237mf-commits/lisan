import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/app/demo.dart';
import 'package:lisan/app/practice.dart';

void main() {
  late DateTime now;
  late MemoryLog store;
  setUp(() {
    now = DateTime.utc(2026, 2, 1);
    store = MemoryLog();
  });
  Future<Practice> open([String data = pathJson]) async {
    final p = Practice(store, MemoryBudget(), () => now, source: data);
    await p.open();
    return p;
  }

  test(
    'unknown without a deadline offers a recovery opportunity after a day',
    () async {
      final p = await open();
      await p.save('start');
      await p.save('answer', choice: '?');
      await p.save('pause');
      now = now.add(const Duration(days: 1));
      final q = await open();
      expect(q.due, isEmpty);
      expect(
        (await store.history()).where((e) => e.result != null).single.result,
        Outcome.unknown,
      );
      await q.save('recover');
      expect(q.active, isTrue);
      expect(q.state['action'], 'recover');
    },
  );
  test('an unprompted family variant is not requested help', () async {
    final p = await open();
    await p.save('start');
    await p.save('answer', choice: 'a');
    await p.save('next');
    await p.save('answer', choice: 'a');
    expect(p.count('related'), 1);
    expect(p.count('assisted'), 0);
  });
  test('a reversed list cannot start on a dependent item', () async {
    final p = await open(
      jsonEncode((jsonDecode(pathJson) as List).reversed.toList()),
    );
    await p.save('start');
    expect(p.current.prereqs, isEmpty);
    expect(p.current.id, 'L0.1.d1.shape');
  });
  Future<void> finishDay(Practice p, {bool unknown = false}) async {
    final seen = <String>{};
    final d = p.day;
    for (var i = 0; i < p.route.length; i++) {
      expect(p.day, d);
      expect(p.eligible(p.index, p.state), isTrue);
      expect(seen.add(p.current.id), isTrue);
      if (p.state['screen'] == 'teach') {
        expect(p.question['example'], isNotEmpty);
        await p.save('answer', choice: 'a');
        expect(p.state['screen'], 'teach');
        await p.save('ready');
      }
      expect(p.taught(p.state), contains(p.current.id));
      if (!unknown && p.question['interaction'] == 'build') {
        final parts = p.pieces;
        final target = p.key.options[p.key.accepted.single]!;
        final order = parts.join() == target ? parts : parts.reversed.toList();
        await p.save('piece', choice: order.first);
        expect(p.state['answer'], isNull);
        await p.save('piece', choice: order.last);
        expect(p.state['answer'], p.key.accepted.single);
      } else {
        await p.save('answer', choice: unknown ? '?' : p.key.accepted.single);
      }
      await p.save(p.dayDone ? 'finish' : 'next');
    }
    expect(p.completed, isTrue);
    expect(p.session!.phase, Phase.completed);
    expect(
      [
        'independent',
        'unknown',
        'related',
        'corrected',
        'assisted',
        'failed',
      ].map(p.count).reduce((a, b) => a + b),
      seen.length,
    );
  }

  test(
    'six complete days survive reversed input and summaries without calendar waits',
    () async {
      final reverse = jsonEncode(
        (jsonDecode(pathJson) as List).reversed.toList(),
      );
      var p = await open(reverse);
      expect(p.days, [1, 2, 3, 4, 5, 6]);
      expect(p.lessons.length, greaterThanOrEqualTo(24));
      await p.save('start');
      for (final d in p.days) {
        expect(p.day, d);
        expect(p.route.length, greaterThanOrEqualTo(4));
        await finishDay(p);
        final currentMs = p.elapsed;
        p = await open(d.isEven ? reverse : pathJson);
        expect(p.completed, isTrue);
        expect(p.elapsed, currentMs);
        expect(p.day, d);
        expect(p.count('assisted'), 0);
        if (d != p.days.last) {
          await p.save('advance');
          expect(p.dayMs, lessThan(1000));
        }
      }
      expect(p.nextDay, isNull);
      expect(p.results, hasLength(p.lessons.length));
      await p.save('revisit');
      expect(p.day, 6);
      expect(p.eligible(p.index, p.state), isTrue);
      expect(p.helped, isTrue);
      await p.save('finish');
      expect(p.completed, isTrue);
    },
  );

  test(
    'only fresh independent recovery clears once, no mastery or synthetic reviews after absence',
    () async {
      var p = await open();
      await p.save('budget');
      await p.save('start');
      for (final d in p.days) {
        await finishDay(p, unknown: true);
        if (d != p.days.last) await p.save('advance');
      }
      expect(p.recovery, isEmpty);
      now = now.add(
        const Duration(hours: 24) - const Duration(milliseconds: 1),
      );
      await p.refresh();
      expect(p.recovery, isEmpty);
      now = now.add(const Duration(milliseconds: 1));
      p = await open();
      expect(p.recovery.toSet(), hasLength(p.lessons.length));
      expect(p.due, isEmpty);
      final id = p.recovery.first;
      await p.save('recover');
      expect(p.current.instruction, isNot(p.lessons[id].instruction));
      await p.save('hint');
      await p.save('answer', choice: p.key.accepted.single);
      expect(p.queue.cleared, isEmpty);
      await p.save('finish');
      now = now.add(const Duration(days: 7));
      p = await open();
      expect(p.recovery, hasLength(p.lessons.length));
      expect(p.budget.current.minutes, 15);
      await p.save('recover');
      final ref = p.current.id;
      await p.save('answer', choice: p.key.accepted.single);
      p = await open();
      expect(p.recovering, isTrue);
      expect(p.current.id, ref);
      await p.save('finish');
      now = now.add(const Duration(days: 7));
      await p.refresh();
      expect(p.queue.cleared, {ref});
      expect(p.recovery, hasLength(p.lessons.length - 1));
      expect(p.due, isEmpty);
      final history = (await store.history())
          .map((e) => StudyEvent.fromJson(jsonDecode(jsonEncode(e))))
          .toList();
      expect(history.where((e) => e.practiceOnly), hasLength(2));
      expect(
        Mastery.replay(
          history,
          await store.plans(),
        ).values.expand((s) => s.accepted),
        isEmpty,
      );
    },
  );

  test('a later edit cannot requeue a successful recovery', () async {
    final p = await open();
    await p.save('start');
    await p.save('answer', choice: '?');
    now = now.add(const Duration(days: 1));
    await p.save('recover');
    final id = p.current.id;
    await p.save('answer', choice: p.key.accepted.single);
    await p.save('answer', choice: '?');
    await p.save('finish');
    now = now.add(const Duration(days: 2));
    final resumed = await open();
    expect(resumed.queue.cleared, {id});
    expect(resumed.recovery, isEmpty);
    expect(resumed.due, isEmpty);
  });

  test(
    'requested explanation and family feedback have distinct reports, assistance leaves independent due alone',
    () async {
      final p = await open();
      await p.save('start');
      await p.save('answer', choice: 'b');
      final deadline = p.nextDue;
      await p.save('explain');
      await p.save('answer', choice: 'a');
      expect(p.count('assisted'), 1);
      expect(p.report(p.index), contains('اولین تلاش نادرست'));
      expect(p.report(p.index), contains('توضیح'));
      expect(p.nextDue, deadline);
      await p.save('next');
      await p.save('answer', choice: 'a');
      expect(p.count('related'), 1);
      now = deadline!;
      await p.refresh();
      expect(p.due, [0]);
      expect(p.recovery, [1]);
      await p.beginReview();
      await p.save('hint');
      await p.save('answer', choice: p.key.accepted.single);
      await p.save('finish');
      expect(p.due, [0]);
      expect(p.recovery, [1]);
    },
  );

  test(
    'unacknowledged teaching cannot be bypassed by switch, pause or reopening',
    () async {
      final rows = jsonDecode(pathJson) as List;
      final direction = rows.firstWhere((r) => r['id'] == 'L0.1.d1.direction');
      final error = rows.firstWhere((r) => r['id'] == 'L0.1.d1.mark');
      error['prereqs'] = [direction['id']];
      final src = jsonEncode(rows.reversed.toList());
      var p = await open(src);
      await p.save('start');
      await p.save('switch');
      await p.save('switch');
      expect(p.current.id, direction['id']);
      expect(p.state['screen'], 'teach');
      await p.save('switch');
      expect(p.current.id, isNot(error['id']));
      await p.save('switch');
      await p.save('switch');
      await p.save('pause');
      p = await open(src);
      await p.save('start');
      expect(p.current.id, direction['id']);
      expect(p.state['screen'], 'teach');
      await p.save('ready');
      await p.save('switch');
      expect(p.current.id, error['id']);
    },
  );

  test(
    'a failed append cannot advance or consume the first opportunity',
    () async {
      final log = FailOnceLog();
      final p = Practice(log, MemoryBudget(), () => now);
      await p.open();
      await p.save('start');
      log.fail = true;
      await expectLater(
        p.save('answer', choice: 'a'),
        throwsA(isA<StorageQuota>()),
      );
      expect(p.results, isEmpty);
      final restored = Practice(log, MemoryBudget(), () => now);
      await restored.open();
      expect(restored.index, p.index);
      expect(restored.state['answer'], isNull);
      await restored.save('answer', choice: 'a');
      expect(restored.count('independent'), 1);
      expect(
        (await log.history()).where((e) => e.kind == ActionKind.attempt),
        hasLength(1),
      );
    },
  );
}

class FailOnceLog extends MemoryLog {
  bool fail = false;
  @override
  Future<bool> appendOnce(StudyEvent event, {void Function()? afterInsert}) {
    if (fail) {
      fail = false;
      throw StorageQuota();
    }
    return super.appendOnce(event, afterInsert: afterInsert);
  }
}
