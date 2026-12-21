import 'dart:convert';
import 'package:learning_core/learning_core.dart';
import 'package:local_store/local_store.dart';
import 'demo.dart';
import 'script_deck.dart';
part 'script_path.dart';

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
  DateTime? nextDue, nextRecovery;
  final recovery = <int>[];
  final queue = RecoveryQueue();
  late final byId = {for (final (i, l) in lessons.indexed) l.id: i};
  late final sequence = List<int>.generate(lessons.length, (i) => i)
    ..sort((a, b) {
      final delta = (meta(a)['rank'] as int).compareTo(meta(b)['rank']);
      return delta != 0 ? delta : lessons[a].id.compareTo(lessons[b].id);
    });
  bool _writing = false, _visible = true;

  Practice(this.store, this.budget, this.now, {String source = pathJson})
    : lessons = parseScript(source);

  SessionPlan get plan => session!.plan;
  bool get reviewing => plan.id != _base.id;
  int get index => state['id'] == null ? first : byId[state['id']] ?? -1;
  Lesson get current =>
      recovering ? retryLesson(lessons[index]) : lessons[index];
  ChoiceKey get key => current.answers as ChoiceKey;
  bool get active => ['lesson', 'teach'].contains(state['screen']);
  bool get completed => state['screen'] == 'summary';
  bool get helped =>
      (state['families'] as List? ?? []).contains(current.family);
  Map get results => state['results'] ?? const {};
  int get elapsed => (state['ms'] as int? ?? 0) + timer.elapsedMilliseconds;
  int? get dueIndex => due.firstOrNull;
  int count(String result) =>
      route.where((i) => results[lessons[i].id] == result).length;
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
        '0.3.0',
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
          if (old.version == '0.2.0' || old.id == 'starter-v1') {
            state['legacy'] = true;
            state['introduced'] = {
              ...taught(state),
              if (state['started'] == true || state['screen'] == 'lesson')
                lessons[first].id,
            }.toList();
            if (state['screen'] == 'lesson' || state['screen'] == 'summary') {
              state['introduced'] = {...taught(state), current.id}.toList();
            }
            state['day'] = dayOf(index);
          }
          budget.select(state['short'] == true ? Budget.short : Budget.normal);
          if (completed && !dayDone) {
            state['screen'] = 'home';
            move(
              state,
              route.firstWhere((i) => !results.containsKey(lessons[i].id)),
            );
            state['pausedScreen'] = state['screen'];
            state['screen'] = 'home';
          }
          await save('migrate');
        }
      }
    }
    if (active &&
        (!eligible(index, state) ||
            (state['screen'] == 'lesson' &&
                !taught(state).contains(current.id)))) {
      await save('align');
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
    if (s.containsKey('detail')) return s;
    s['id'] = original.id;
    s['started'] =
        s['started'] == true ||
        s['action'] == 'pause' ||
        s['screen'] == 'lesson' ||
        s.containsKey('index');
    s.remove('index');
    final families = <String>{}, asked = <String>{}, hints = <String>{};
    final answers = <String, String>{};
    s['results'] = <String, String>{};
    for (final e in await store.history()) {
      if (e.session != old.plan.id || e.item == null) continue;
      final id = e.item!.id;
      if (e.kind == ActionKind.hint) {
        asked.add(id);
        if (jsonDecode(e.data)['action'] == 'hint') hints.add(id);
      }
      s['asked'] = asked.toList();
      if (e.kind == ActionKind.attempt) {
        final value = jsonDecode(e.data)['answer'] as String;
        answers[id] = value;
        _record(
          s,
          id,
          value == '?' ? Outcome.unknown : e.result!,
          value,
          e.help || families.contains(e.item!.family),
        );
      }
      families.add(e.item!.family);
    }
    return {
      ...s,
      'families': families.toList(),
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
    final scheduled = {
      for (final l in lessons)
        if (schedule.containsKey((key: _item(l).key(_base.owner), sound: null)))
          l.id,
    };
    queue.replay(history, flags, scheduled);
    recovery.clear();
    nextRecovery = null;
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
      final retry = queue.at(lesson.id);
      if (retry != null) {
        if (!retry.isAfter(instant)) {
          recovery.add(i);
        } else if (nextRecovery == null || retry.isBefore(nextRecovery!)) {
          nextRecovery = retry;
        }
      }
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
    recovery.sort((a, b) {
      final order = queue
          .at(lessons[a].id)!
          .compareTo(queue.at(lessons[b].id)!);
      return order != 0
          ? order
          : sequence.indexOf(a).compareTo(sequence.indexOf(b));
    });
    nextDue = future;
  }

  Future<void> beginReview({bool remedial = false}) async {
    if (reviewing || _writing) return;
    await refresh();
    final i = remedial ? recovery.firstOrNull : dueIndex;
    if (i == null || !eligible(i, state)) return;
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
      'action': remedial ? 'recover' : 'review',
      'mode': remedial ? 'recovery' : 'review',
      'day': dayOf(i),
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

  Future<void> save(String action, {String? choice}) async {
    if (_writing) return;
    if (action == 'recover') return beginReview(remedial: true);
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
      case 'align':
        move(next, index);
      case 'revisit':
        if (!completed || reviewing) return;
        move(next, route.first);
      case 'advance':
        final d = nextDay;
        if (!completed || reviewing || d == null) return;
        next['legacy'] = false;
        next['dayStart'] = next['ms'];
        next['started'] = true;
        move(
          next,
          group(d).firstWhere((i) => !results.containsKey(lessons[i].id)),
        );
      case 'start':
        if (completed || active) return;
        if (!reviewing && !eligible(index, next)) {
          move(next, index);
        } else if (next['pausedScreen'] != null) {
          next['screen'] = next.remove('pausedScreen');
        } else if (!reviewing && !taught(next).contains(current.id)) {
          move(next, index, home: index == first);
        } else {
          next['screen'] = 'lesson';
        }
        next['started'] = true;
      case 'ready':
        if (state['screen'] != 'teach' || !eligible(index, state)) return;
        next['introduced'] = {...taught(next), current.id}.toList();
        next['screen'] = 'lesson';
      case 'pause':
        if (!active) return;
        kind = ActionKind.pause;
        phase = Phase.paused;
        next['pausedScreen'] = state['screen'];
        next['screen'] = 'home';
      case 'next':
      case 'switch':
        if (!active ||
            reviewing ||
            (action == 'next' && state['answer'] == null)) {
          return;
        }
        final i = destination(switching: action == 'switch');
        if (i == null) return;
        move(next, i);
      case 'piece':
        if (state['screen'] != 'lesson' ||
            !pieces.contains(choice) ||
            piece == choice) {
          return;
        }
        if (piece == null) {
          next['piece'] = choice;
        } else {
          final assembled = '$piece$choice';
          final response = key.options.entries
              .singleWhere((e) => e.value == assembled)
              .key;
          return _save('answer', response);
        }
      case 'resetBuild':
        next.remove('piece');
      case 'hint':
      case 'explain':
        if (state['screen'] != 'lesson') return;
        kind = ActionKind.hint;
        help = true;
        next[action] = true;
        next['asked'] = {...?state['asked'] as List?, current.id}.toList();
        if (action == 'hint') {
          next['hints'] = {...?state['hints'] as List?, current.id}.toList();
        }
        families.add(current.family);
      case 'answer':
        if (state['screen'] != 'lesson' ||
            choice == null ||
            (!reviewing &&
                (!eligible(index, state) ||
                    !taught(state).contains(current.id)))) {
          return;
        }
        if (state['answer'] == choice) {
          if (piece != null) return _save('resetBuild', null);
          return;
        }
        next.remove('piece');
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
        _record(next, current.id, outcome, choice, help);
        families.add(current.family);
      case 'finish':
        if (!active || (reviewing ? state['answer'] == null : !dayDone)) {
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
      practiceOnly: recovering && kind == ActionKind.attempt,
    );
    await store.appendOnce(event);
    final exitReview = reviewing && kind == ActionKind.finish;
    _use(Session(plan, event), next);
    if (exitReview) _use(await store.resume(_base.id));
    if (outcome != null || kind == ActionKind.finish) await refresh();
  }
}
