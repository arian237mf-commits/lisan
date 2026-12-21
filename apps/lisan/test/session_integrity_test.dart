import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/app/demo.dart';
import 'package:lisan/app/practice.dart';
import 'package:lisan/app/script_deck.dart';
import 'package:lisan/features/practice_view.dart';
import 'package:lisan/main.dart';
import 'lesson_flow_test.dart' show tapLabel;

void main() {
  late MemoryLog log;
  late DateTime now;
  setUp(() {
    log = MemoryLog();
    now = DateTime.utc(2026, 1, 2);
  });

  Future<Practice> open([String source = demoJson]) async {
    final p = Practice(log, MemoryBudget(), () => now, source: source);
    await p.open();
    return p;
  }

  test(
    'rejects duplicate id, invalid key, leaked answer and bad prerequisites',
    () {
      for (final change in <void Function(List)>[
        (l) => l[1]['id'] = l[0]['id'],
        (l) => l[1]['accept'] = ['missing'],
        (l) => l[0]['instruction'] = 'گزینه «بَ» را بزن.',
        (l) => l[2]['prereqs'] = ['absent'],
        (l) => l[0]['prereqs'] = [l[1]['id']],
        (l) => l[4]['day'] = 1,
        (l) => l[3]['production'] = true,
      ]) {
        final rows = jsonDecode(demoJson) as List;
        change(rows);
        expect(() => parseScript(jsonEncode(rows)), throwsFormatException);
      }
      final list = parseScript(demoJson);
      for (final l in list) {
        expect(() => Lesson.parse(l.toJson()), throwsFormatException);
      }
    },
  );

  test(
    'double submission and returning to a family never add mastery',
    () async {
      final p = await open();
      await p.save('start');
      await Future.wait([
        p.save('answer', choice: 'b'),
        p.save('answer', choice: 'b'),
      ]);
      await p.save('answer', choice: 'b');
      expect(
        (await log.history()).where((e) => e.result != null),
        hasLength(1),
      );
      await p.save('switch');
      await p.save('answer', choice: 'a');
      for (var i = 1; i < p.lessons.length; i++) {
        await p.save('switch');
        if (p.state['screen'] == 'teach') await p.save('ready');
      }
      expect(p.state['answer'], 'b');
      expect(p.helped, isTrue);
      await p.save('answer', choice: 'a');
      expect(
        p.count('assisted') + p.count('related') + p.count('corrected'),
        2,
      );
      expect(p.count('assisted'), 0);
      expect(p.count('related'), 1);
      expect(p.count('corrected'), 1);
      expect(p.report(0), contains('اولین تلاش نادرست'));
      expect(p.report(0), contains('اصلاح شد'));
      final mastery = Mastery.replay(await log.history(), await log.plans());
      expect(
        mastery.values.expand((v) => v.accepted).single.result,
        Outcome.fail,
      );
    },
  );

  test(
    'plan cursor and stored answer survive reordering and an extra activity',
    () async {
      final p = await open();
      await p.save('start');
      await p.save('answer', choice: 'b');
      final rows = (jsonDecode(demoJson) as List).reversed.toList();
      var q = await open(jsonEncode(rows));
      expect(q.current.id, 'L0.1.d1.shape');
      expect(q.index, 5);
      expect(q.state['answer'], 'b');
      await q.save('answer', choice: 'a');
      final event = (await log.history()).last;
      expect(event.item!.id, 'L0.1.d1.shape');
      expect(event.cursor, 0);
      rows.add({
        ...rows.first,
        'id': 'L0.1.d2.extra',
        'sense_id': 'extra',
        'instruction': 'شرح مناسب را انتخاب کن.',
      });
      q = await open(jsonEncode(rows));
      expect(q.state['answer'], 'a');
      await q.save('next');
      expect(q.current.id, 'L0.1.d1.dot');
      for (
        var n = 0;
        n < q.lessons.length && q.current.id != 'L0.1.d2.extra';
        n++
      ) {
        expect(q.eligible(q.index, q.state), isTrue);
        if (q.state['screen'] == 'teach') await q.save('ready');
        await q.save('answer', choice: q.key.accepted.single);
        await q.save('next');
      }
      expect(q.current.id, 'L0.1.d2.extra');
      expect(q.taught(q.state), contains('L0.1.d2.ta'));
      expect(q.state['answer'], isNull);
      expect(q.lessons, hasLength(7));
    },
  );

  test(
    'original and numbered review plans retain their own indexes after upgrade',
    () async {
      final lessons = parseScript(demoJson);
      for (final id in ['starter-v1', 'starter-v1:2', 'starter-v1:10']) {
        final plan = SessionPlan(id, 'local', 'UTC', '0.1.0', 1, [
          for (final lesson in lessons.take(2))
            StudyItem.lesson(lesson, 'starter-dev'),
        ]);
        await log.begin(plan);
        final index = id.endsWith(':10') ? 1 : 0;
        await log.appendOnce(
          StudyEvent(
            '$id:0',
            id,
            0,
            now,
            25,
            ActionKind.attempt,
            Phase.graded,
            index,
            item: plan.items[index],
            result: Outcome.fail,
            data: jsonEncode({
              'screen': 'lesson',
              'answer': 'b',
              'helped': true,
              'index': index,
              'ms': 25,
              'short': true,
            }),
          ),
        );
      }
      final original = jsonEncode(await log.history());
      final rows = (jsonDecode(demoJson) as List).reversed.toList();
      final p = await open(jsonEncode(rows));
      expect(p.plan.id, 'starter-v1:10');
      expect(p.current.id, 'L0.1.d1.dot');
      expect(p.state['answer'], 'b');
      expect(p.budget.current, Budget.short);
      await p.save('finish');
      expect(p.current.id, 'L0.1.d1.shape');
      expect(p.budget.current, Budget.short);
      expect(p.state['answer'], 'b');
      expect(jsonEncode((await log.history()).take(3).toList()), original);
      expect((await open()).reviewing, isFalse);
    },
  );

  test(
    'two directions with identical senses have independent deadlines',
    () async {
      final rows = jsonDecode(demoJson) as List;
      rows[2]['direction'] = 'describe';
      rows[2]['sense_id'] = rows[0]['sense_id'];
      final p = await open(jsonEncode(rows));
      await p.save('start');
      await p.save('answer', choice: 'a');
      now = now.add(const Duration(minutes: 3));
      await p.save('switch');
      await p.save('switch');
      await p.save('ready');
      await p.save('answer', choice: 'b');
      now = now.add(const Duration(hours: 23, minutes: 57));
      await p.refresh();
      expect(p.due, [0]);
      expect(p.nextDue, now.add(const Duration(minutes: 3)));
      now = p.nextDue!;
      await p.refresh();
      expect(p.due, [0, 2]);
      await p.beginReview();
      await p.save('hint');
      await p.save('answer', choice: 'a');
      await p.save('finish');
      expect(p.due, [2, 0]);
    },
  );

  testWidgets(
    'active time stops behind another screen and in background, resume checks due',
    (t) async {
      await t.pumpWidget(
        Lisan(store: log, budget: MemoryBudget(), now: () => now),
      );
      await t.pumpAndSettle();
      await tapLabel(t, 'شروع درس');
      final p = t.widget<PracticeView>(find.byType(PracticeView)).practice;
      expect(p.timer.isRunning, isTrue);
      expect(find.textContaining('«بَ»'), findsNothing);
      await tapLabel(t, 'بِ');
      await tapLabel(t, 'بازشنیدن صدا');
      expect(p.timer.isRunning, isFalse);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(p.timer.isRunning, isTrue);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pumpAndSettle();
      expect(p.timer.isRunning, isFalse);
      now = now.add(const Duration(days: 1));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(p.timer.isRunning, isTrue);
      expect(find.text('مرور سررسید'), findsOneWidget);
      await tapLabel(t, 'مکث');
      expect(p.timer.isRunning, isFalse);
    },
  );

  testWidgets(
    'an open Today screen updates at the deadline without a restart',
    (t) async {
      await t.pumpWidget(
        Lisan(store: log, budget: MemoryBudget(), now: () => now),
      );
      await t.pumpAndSettle();
      await tapLabel(t, 'شروع درس');
      await tapLabel(t, 'بَ');
      await tapLabel(t, 'مکث');
      expect(find.textContaining('نزدیک‌ترین مرور'), findsOneWidget);
      now = now.add(const Duration(days: 1));
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('مرور سررسید'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
