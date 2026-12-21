import 'dart:convert';
import 'package:learning_core/learning_core.dart';
import 'package:local_store/local_store.dart';
import 'demo.dart';
import 'script_deck.dart';

/// Session snapshots point to immutable plan items by id. The event cursor is
/// always relative to its original plan, even when the catalog order changes.
class Practice {
  final AttemptLog store;
  final TimeBudget budget;
  final Stopwatch timer = Stopwatch();
  final DateTime Function() now;
  final List<Lesson> lessons;
  late SessionPlan _base;
  Session? session;
  Map<String, dynamic> state = {};
  final due = <int>[];
  DateTime? nextDue;
  bool _writing = false, _visible = true;

  Practice(this.store, this.budget, this.now, {String source = demoJson})
    : lessons = parseScript(source);

  SessionPlan get plan => session!.plan;
  bool get reviewing => plan.id != _base.id;
  int get index =>
      state['id'] == null ? 0 : lessons.indexWhere((l) => l.id == state['id']);
  Lesson get current => lessons[index];
  ChoiceKey get key => current.answers as ChoiceKey;
  bool get active => ['lesson', 'teach'].contains(state['screen']);
  bool get completed => state['screen'] == 'summary';
  bool get helped =>
      (state['families'] as List? ?? []).contains(current.family);
  Map get results => state['results'] ?? const {};
  int get elapsed => (state['ms'] as int? ?? 0) + timer.elapsedMilliseconds;
  int? get dueIndex => due.firstOrNull;
  int count(String result) => results.values.where((r) => r == result).length;
  StudyItem _item(Lesson lesson) => StudyItem.lesson(lesson, 'starter-dev');

  void visible(bool value) {
    _visible = value;
    if (value && active) {
      timer.start();
    } else {
      timer.stop();
    }
  }

  static int _turn(String id) => int.parse(id.split(':').last);
  static List<SessionPlan> _ordered(List<SessionPlan> plans, String prefix) =>
      plans.where((p) => RegExp('^$prefix:[0-9]+\$').hasMatch(p.id)).toList()
        ..sort((a, b) => _turn(a.id).compareTo(_turn(b.id)));

  Future<void> open() async {
    final plans = await store.plans();
    final bases = _ordered(plans, 'script-v2');
    final previous =
        bases.lastOrNull ??
        plans.where((p) => p.id == 'starter-v1').firstOrNull;
    final items = lessons.map(_item).toList();
    for (final old in previous?.items ?? <StudyItem>[]) {
      if (!items.any((i) => jsonEncode(i) == jsonEncode(old))) {
        throw LogConflict();
      }
    }
    if (bases.isEmpty || previous!.items.length != items.length) {
      final n = bases.isEmpty ? 1 : _turn(bases.last.id) + 1;
      _base = SessionPlan(
        'script-v2:$n',
        'local',
        now().timeZoneName,
        '0.2.0',
        n,
        items,
      );
      await store.begin(_base);
    } else {
      _base = previous;
    }
    final base = await store.resume(_base.id);
    _use(base);
    // A crash between begin and the first append leaves an empty target.
    if (base.last == null) {
      final old = plans
          .where(
            (p) =>
                p.id ==
                (_turn(_base.id) == 1
                    ? 'starter-v1'
                    : 'script-v2:${_turn(_base.id) - 1}'),
          )
          .firstOrNull;
      if (old != null) {
        final original = await store.resume(old.id);
        if (original.last != null) {
          state = await _read(original);
          budget.select(state['short'] == true ? Budget.short : Budget.normal);
          if (completed && results.length < lessons.length) {
            state['screen'] = 'home';
            _move(state, lessons.indexWhere((l) => !results.containsKey(l.id)));
            state['pausedScreen'] = state['screen'];
            state['screen'] = 'home';
          }
          await save('migrate');
        }
      }
    }
    final reviews = [
      ..._ordered(plans, 'starter-v1'),
      ..._ordered(plans, 'script-review'),
    ];
    for (final review in reviews.reversed) {
      final latest = await store.resume(review.id);
      if (latest.last == null) continue;
      if (latest.phase != Phase.completed) {
        final snapshot = await _read(latest);
        _use(latest, snapshot);
      }
      break;
    }
    await refresh();
    visible(_visible);
  }

  Future<Map<String, dynamic>> _read(Session old) async {
    final s = jsonDecode(old.last!.data) as Map<String, dynamic>;
    final original = old.plan.items[old.last!.cursor];
    if (!lessons.any((l) => jsonEncode(_item(l)) == jsonEncode(original))) {
      throw LogConflict();
    }
    if (s['id'] != null && s['id'] != original.id) throw LogConflict();
    if (!old.plan.id.startsWith('starter-v1')) return s;
    // Legacy index belongs to the stored plan. Never use it on the new list.
    s['id'] = original.id;
    s['started'] =
        s['action'] == 'pause' ||
        s['screen'] == 'lesson' ||
        s.containsKey('index');
    s.remove('index');
    final families = <String>{};
    final results = <String, String>{};
    final answers = <String, String>{};
    final hints = <String>{};
    for (final e in await store.history()) {
      if (e.session != old.plan.id || e.item == null) continue;
      final id = e.item!.id;
      families.add(e.item!.family);
      if (e.kind == ActionKind.hint) hints.add(id);
      if (e.kind == ActionKind.attempt) {
        final value = jsonDecode(e.data)['answer'] as String;
        answers[id] = value;
        _record(results, id, e.result!, e.help, value);
      }
    }
    return {
      ...s,
      'families': families.toList(),
      'results': results,
      'answers': answers,
      'hints': hints.toList(),
    };
  }

  void _use(Session next, [Map<String, dynamic>? snapshot]) {
    session = next;
    state =
        snapshot ??
        (next.last == null ? <String, dynamic>{} : jsonDecode(next.last!.data));
    if (next.last != null &&
        (index < 0 || next.plan.items[next.cursor].id != current.id)) {
      throw LogConflict();
    }
    budget.select(state['short'] == true ? Budget.short : Budget.normal);
    timer
      ..stop()
      ..reset();
    visible(_visible);
  }

  Future<void> refresh() async {
    final history = await store.history();
    final flags = store is LocalLog
        ? await PackStore(store as LocalLog, now).invalidations()
        : <String, EvidenceFlag>{};
    final schedule = Review.replay(history, await store.plans(), flags: flags);
    final times = <int, DateTime>{};
    final lastPractice = <String, DateTime>{};
    for (final e in history) {
      if (e.kind == ActionKind.attempt &&
          e.session.startsWith('script-review:')) {
        lastPractice[e.item!.id] = e.utc;
      }
    }
    final instant = now().toUtc();
    DateTime? future;
    for (final (i, lesson) in lessons.indexed) {
      final key = _item(lesson).key(_base.owner);
      final at = schedule[(key: key, sound: null)]?.due;
      if (at == null) continue;
      if (at.isAfter(instant)) {
        if (future == null || at.isBefore(future)) future = at;
      } else {
        // An aided review stays due, but cannot monopolize the queue.
        final seen = lastPractice[lesson.id];
        times[i] = seen != null && !seen.isBefore(at)
            ? instant.add(const Duration(microseconds: 1))
            : at;
      }
    }
    due
      ..clear()
      ..addAll(times.keys)
      ..sort((a, b) {
        final cmp = times[a]!.compareTo(times[b]!);
        if (cmp != 0) return cmp;
        final x = lastPractice[lessons[a].id], y = lastPractice[lessons[b].id];
        return x != null && y != null && x != y
            ? x.compareTo(y)
            : a.compareTo(b);
      });
    nextDue = future;
  }

  Future<void> beginReview() async {
    if (reviewing || _writing) return;
    await refresh();
    final i = dueIndex;
    if (i == null) return;
    if (active) await save('pause');
    final previous = _ordered(await store.plans(), 'script-review');
    final turn = previous.isEmpty ? 1 : _turn(previous.last.id) + 1;
    final next = SessionPlan(
      'script-review:$turn',
      _base.owner,
      now().timeZoneName,
      _base.version,
      turn,
      [_item(lessons[i])],
    );
    await store.begin(next);
    final initial = {
      'id': lessons[i].id,
      'action': 'review',
      'screen': 'lesson',
      'ms': 0,
      'short': budget.current == Budget.short,
    };
    final start = StudyEvent(
      '${next.id}:0',
      next.id,
      0,
      now().toUtc(),
      0,
      ActionKind.resume,
      Phase.active,
      0,
      data: jsonEncode(initial),
    );
    await store.appendOnce(start);
    _use(Session(next, start), initial);
  }

  static void _record(
    Map<String, String> results,
    String id,
    Outcome result,
    bool help,
    String choice,
  ) {
    if (results[id] == 'independent' || results[id] == 'assisted') return;
    if (result == Outcome.pass) {
      results[id] = help ? 'assisted' : 'independent';
    } else if (choice == '?' || result == Outcome.unknown) {
      results.putIfAbsent(id, () => 'unknown');
    } else {
      results[id] = 'failed';
    }
  }

  void _move(Map<String, dynamic> target, int i) {
    final id = lessons[i].id;
    target['id'] = id;
    target['answer'] = target['answers']?[id];
    target['hint'] = (target['hints'] as List? ?? []).contains(id);
    target['explain'] = false;
    target['screen'] =
        lessons[i].toJson()["day"] == 2 &&
            !(target['introduced'] as List? ?? []).contains(id)
        ? 'teach'
        : 'lesson';
  }

  Future<void> save(String action, {String? choice}) async {
    if (_writing) return;
    _writing = true;
    try {
      await _save(action, choice);
    } finally {
      _writing = false;
    }
  }

  Future<void> _save(String action, String? choice) async {
    final before = session!;
    final delta = timer.elapsedMilliseconds;
    final next = <String, dynamic>{
      ...state,
      'id': current.id,
      'action': action,
      'ms': (state['ms'] ?? 0) + delta,
      'short': budget.current == Budget.short,
    };
    final families = <String>{...?(state['families'] as List?)?.cast<String>()};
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
      case 'revisit':
        if (!completed || reviewing) return;
        _move(next, 0);
        next['screen'] = 'lesson';
        break;
      case 'start':
        if (completed) return;
        next['started'] = true;
        next['screen'] = state['pausedScreen'] ?? 'lesson';
        next.remove('pausedScreen');
      case 'ready':
        if (state['screen'] != 'teach') return;
        next['introduced'] = [...?state['introduced'] as List?, current.id];
        next['screen'] = 'lesson';
      case 'pause':
        if (!active) return;
        kind = ActionKind.pause;
        phase = Phase.paused;
        next['pausedScreen'] = state['screen'];
        next['screen'] = 'home';
      case 'next':
      case 'switch':
        if (!active || reviewing) return;
        final destination =
            Iterable.generate(
                  lessons.length,
                  (n) => (index + n + 1) % lessons.length,
                )
                .where(
                  (i) =>
                      action == 'switch' || !results.containsKey(lessons[i].id),
                )
                .firstOrNull;
        if (destination == null) return;
        _move(next, destination);
      case 'hint':
      case 'explain':
        if (state['screen'] != 'lesson') return;
        kind = ActionKind.hint;
        help = true;
        next[action] = true;
        if (action == 'hint') {
          next['hints'] = {...?state['hints'] as List?, current.id}.toList();
        }
        families.add(current.family);
      case 'answer':
        if (state['screen'] != 'lesson' || state['answer'] == choice) return;
        if (choice != '?' && !key.options.containsKey(choice)) {
          throw ArgumentError();
        }
        help = helped;
        kind = ActionKind.attempt;
        phase = Phase.graded;
        outcome = choice == '?'
            ? Outcome.unknown
            : key.accepted.contains(choice)
            ? Outcome.pass
            : Outcome.fail;
        next['answer'] = choice;
        next['answers'] = {...?state['answers'] as Map?, current.id: choice};
        final records = Map<String, String>.from(results);
        _record(records, current.id, outcome, help, choice!);
        next['results'] = records;
        families.add(current.family);
      case 'finish':
        if (!active ||
            (reviewing
                ? state['answer'] == null
                : results.length != lessons.length)) {
          return;
        }
        kind = ActionKind.finish;
        phase = Phase.completed;
        next['screen'] = 'summary';
      case 'budget':
        next['short'] = budget.current != Budget.short;
      case 'migrate':
      case 'checkpoint':
        break;
      default:
        throw ArgumentError(action);
    }
    if (completed && next['screen'] == 'summary') phase = Phase.completed;
    next['families'] = families.toList();
    final cursor = plan.items.indexWhere((i) => i.id == next['id']);
    if (cursor < 0) throw LogConflict();
    final event = StudyEvent(
      '${plan.id}:${before.next}',
      plan.id,
      before.next,
      now().toUtc(),
      delta,
      kind,
      phase,
      cursor,
      item: kind == ActionKind.hint || kind == ActionKind.attempt
          ? plan.items[cursor]
          : null,
      data: jsonEncode(next),
      help: help,
      result: outcome,
    );
    await store.appendOnce(event);
    final exitReview = reviewing && kind == ActionKind.finish;
    _use(Session(plan, event), next);
    if (exitReview) _use(await store.resume(_base.id));
    if (outcome != null || kind == ActionKind.finish) await refresh();
  }
}
