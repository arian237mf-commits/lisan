import 'package:local_store/local_store.dart';
import 'dart:convert';
import 'package:learning_core/learning_core.dart';
import 'demo.dart';

/// A local, ungraded orientation and two variants of the starter task.
class Practice {
  final AttemptLog store;
  final TimeBudget budget;
  final Stopwatch timer = Stopwatch();
  late final List<Lesson> lessons;
  late SessionPlan plan;
  final DateTime Function() now;
  int? dueIndex;
  int turn = 0;

  Session? session;
  Map<String, dynamic> state = {};
  Practice(this.store, this.budget, this.now);
  Future<void> open() async {
    final row = jsonDecode(demoJson) as Map<String, dynamic>;
    lessons = [
      Lesson.parse(row, development: true),
      Lesson.parse({
        ...row,
        'id': 'L0.1.d1.dot',
        'instruction':
            'نقطهٔ ب زیر بدنه است. برای تمرین جای نقطه، حرفی را انتخاب کن که یک نقطه زیر بدنه دارد.',
        'goal': 'تشخیص جای نقطه',
        'sense_id': 'shape-dot',
        'choices': [
          {'id': 'a', 'text': 'ب'},
          {'id': 'b', 'text': 'ت'},
        ],
        'feedback': {
          'a': 'یک نقطه زیر بدنه پیدا کردی.',
          'b': 'یک نقطه زیر بدنه را جست‌وجو کن.',
        },
        'hint': 'پایین بدنه را ببین.',
      }, development: true),
    ];
    final plans = await store.plans();
    final previous = plans
        .where((s) => s.id.startsWith('starter-v1:'))
        .toList();
    for (final p in previous) {
      final t = int.parse(p.id.split(':').last);
      if (t > turn) turn = t;
    }
    final old = plans
        .where((s) => s.id == (turn == 0 ? 'starter-v1' : 'starter-v1:$turn'))
        .firstOrNull;
    plan =
        old ??
        SessionPlan('starter-v1', 'local', now().timeZoneName, '0.1.0', 1, [
          for (final lesson in lessons) StudyItem.lesson(lesson, 'starter-dev'),
        ]);
    await store.begin(plan);
    session = await store.resume(plan.id);
    if (session!.last != null) {
      state = jsonDecode(session!.last!.data);
      budget.select(state['short'] == true ? Budget.short : Budget.normal);
    }
    await refresh();
    if (active) timer.start();
  }

  Future<void> refresh() async {
    final history = await store.history();
    final flags = store is LocalLog
        ? await PackStore(store as LocalLog, now).invalidations()
        : <String, EvidenceFlag>{};
    final schedule = Review.replay(history, await store.plans(), flags: flags);
    final pool = <Activity>[];
    for (final (i, item) in plan.items.indexed) {
      final due = schedule[(key: item.key(plan.owner), sound: null)]?.due;
      if (due == null || due.isAfter(now().toUtc())) continue;
      if (turn > 0 &&
          session!.last != null &&
          now().toUtc().difference(session!.last!.utc) <
              const Duration(days: 1)) {
        continue;
      }
      pool.add(
        Activity(
          '$i',
          item.family,
          lessons[i].seconds,
          Activity.priority(1, 1, 1, 0, 0),
          licensed: true,
          due: due,
        ),
      );
    }
    final selected = Planner.plan(pool, DayPlan(budget.current).minutes.last);
    dueIndex = selected.isEmpty ? null : int.parse(selected.first.id);
  }

  Future<void> beginReview() async {
    final i = dueIndex;
    if (i == null) return;
    final nextPlan = SessionPlan(
      'starter-v1:${turn + 1}',
      plan.owner,
      now().timeZoneName,
      plan.version,
      turn + 2,
      plan.items,
    );
    await store.begin(nextPlan);
    final next = await store.resume(nextPlan.id);
    final initial = {
      'action': 'review',
      'screen': 'lesson',
      'index': i,
      'ms': 0,
      'short': budget.current == Budget.short,
    };
    final start = StudyEvent(
      '${nextPlan.id}:0',
      nextPlan.id,
      0,
      now().toUtc(),
      0,
      ActionKind.resume,
      Phase.active,
      i,
      data: jsonEncode(initial),
    );
    if (next.last != null) throw LogConflict();
    await store.appendOnce(start);
    turn++;
    plan = nextPlan;
    state = initial;
    session = Session(plan, start);
    dueIndex = null;
    timer
      ..reset()
      ..start();
  }

  int get index => state['index'] ?? 0;
  Lesson get current => lessons[index];
  ChoiceKey get key => current.answers as ChoiceKey;
  bool get active => state['screen'] == 'lesson';
  bool get helped => state['helped'] == true;
  int get elapsed => (state['ms'] as int? ?? 0) + timer.elapsedMilliseconds;
  int get remaining => (budget.current.minutes - elapsed ~/ 60000).clamp(
    0,
    budget.current.minutes,
  );

  Future<void> save(String action, {String? choice}) async {
    final next = {
      ...state,
      'action': action,
      'ms': elapsed,
      'short': budget.current == Budget.short,
    };
    final before = session!;
    var kind = ActionKind.resume;
    var phase = Phase.active;
    Outcome? outcome;
    var help = false;
    switch (action) {
      case 'check':
        next['screen'] = 'check';
        next['step'] = 0;
      case 'unknown':
      case 'noMic':
      case 'selfYes':
      case 'selfNo':
        final n = (state['step'] as int) + 1;
        next['step'] = n;
        if (n == 4) next['screen'] = 'home';
      case 'stop':
        next['screen'] = 'home';
      case 'start':
        next['screen'] = 'lesson';
      case 'pause':
        kind = ActionKind.pause;
        phase = Phase.paused;
        next['screen'] = 'home';
      case 'switch':
        next['index'] = 1 - index;
        next.remove('answer');
        next.remove('hint');
      case 'hint':
        kind = ActionKind.hint;
        help = true;
        next['hint'] = true;
        next['helped'] = true;
      case 'answer':
        if (choice != '?' && !key.options.containsKey(choice)) {
          throw ArgumentError();
        }
        help = helped;
        kind = ActionKind.attempt;
        phase = Phase.graded;
        outcome = key.accepted.contains(choice) ? Outcome.pass : Outcome.fail;
        next['answer'] = choice;
        next['helped'] = true;
      case 'budget':
        next['short'] = budget.current != Budget.short;
      default:
        throw ArgumentError(action);
    }
    final event = StudyEvent(
      '${plan.id}:${before.next}',
      plan.id,
      before.next,
      now().toUtc(),
      timer.elapsedMilliseconds,
      kind,
      phase,
      next['index'] ?? 0,
      item: kind == ActionKind.hint || kind == ActionKind.attempt
          ? plan.items[index]
          : null,
      data: jsonEncode(next),
      help: help,
      result: outcome,
    );
    await store.appendOnce(event);
    session = Session(plan, event);
    state = next;
    budget.select(next['short'] ? Budget.short : Budget.normal);
    timer
      ..stop()
      ..reset();
    if (active) timer.start();
  }
}
