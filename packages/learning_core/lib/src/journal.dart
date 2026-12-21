import 'dart:convert';
import 'lesson.dart';

enum Phase { planned, active, paused, submitted, graded, completed, abandoned }

enum Outcome { pass, fail, partial, unknown }

enum ActionKind { attempt, hint, grade, supersede, pause, resume, finish }

class LogConflict implements Exception {}

class StorageQuota implements Exception {}

typedef Observation = ({
  String owner,
  String concept,
  String sense,
  String register,
  String skill,
  String direction,
  int rubric,
});

class StudyItem {
  final String id, pack, concept, sense, register, skill, direction, family;
  final int revision, rubric;
  const StudyItem(
    this.id,
    this.pack,
    this.revision,
    this.concept,
    this.sense,
    this.register,
    this.skill,
    this.direction,
    this.rubric,
    this.family,
  );
  factory StudyItem.lesson(Lesson lesson, String pack) {
    final j = lesson.toJson();
    return StudyItem(
      lesson.id,
      pack,
      lesson.rev,
      j['concept_id'],
      j['sense_id'],
      j['register'],
      j['skill'],
      j['direction'],
      j['rubric_rev'],
      lesson.family,
    );
  }
  Observation key(String owner) => (
    owner: owner,
    concept: concept,
    sense: sense,
    register: register,
    skill: skill,
    direction: direction,
    rubric: rubric,
  );
  List<Object> toJson() => [
    id,
    pack,
    revision,
    concept,
    sense,
    register,
    skill,
    direction,
    rubric,
    family,
  ];
  factory StudyItem.fromJson(List j) =>
      StudyItem(j[0], j[1], j[2], j[3], j[4], j[5], j[6], j[7], j[8], j[9]);
}

class SessionPlan {
  final String id, owner, zone, version;
  final int seed;
  final List<StudyItem> items;
  SessionPlan(
    this.id,
    this.owner,
    this.zone,
    this.version,
    this.seed,
    List<StudyItem> items,
  ) : items = List.unmodifiable(items) {
    if ([id, owner, zone, version].any((v) => v.trim().isEmpty) ||
        items.isEmpty) {
      throw const FormatException('session');
    }
    final refs = <String>{};
    for (final i in items) {
      if (i.toJson().whereType<String>().any((v) => v.trim().isEmpty) ||
          i.revision < 1 ||
          i.rubric < 1 ||
          !refs.add(jsonEncode([i.id, i.pack, i.revision]))) {
        throw const FormatException('item');
      }
    }
  }
  Map<String, Object> toJson() => {
    'id': id,
    'owner': owner,
    'zone': zone,
    'version': version,
    'seed': seed,
    'items': items,
  };
  factory SessionPlan.fromJson(Map j) => SessionPlan(
    j['id'],
    j['owner'],
    j['zone'],
    j['version'],
    j['seed'],
    [for (final item in j['items']) StudyItem.fromJson(item)],
  );
}

class StudyEvent {
  final String id, session, data;
  final int sequence, durationMs, cursor;
  final DateTime utc;
  final ActionKind kind;
  final Phase phase;
  final String? parent;
  final StudyItem? item;
  final Outcome? result;
  final bool help;
  final bool practiceOnly;
  StudyEvent(
    this.id,
    this.session,
    this.sequence,
    this.utc,
    this.durationMs,
    this.kind,
    this.phase,
    this.cursor, {
    this.item,
    this.result,
    this.parent,
    this.data = '',
    this.help = false,
    this.practiceOnly = false,
  }) {
    final scoring = [
      ActionKind.attempt,
      ActionKind.grade,
      ActionKind.supersede,
    ].contains(kind);
    if (id.trim().isEmpty ||
        session.trim().isEmpty ||
        !utc.isUtc ||
        durationMs < 0 ||
        cursor < 0 ||
        sequence < 0 ||
        (item != null) != (scoring || kind == ActionKind.hint) ||
        scoring != (result != null) ||
        (kind == ActionKind.hint && !help) ||
        (parent != null) != (scoring && kind != ActionKind.attempt) ||
        parent == id) {
      throw const FormatException('event');
    }
  }
  Map<String, dynamic> toJson() => {
    'id': id,
    'session': session,
    'index': sequence,
    'utc': utc.toIso8601String(),
    'duration': durationMs,
    'kind': kind.name,
    'phase': phase.name,
    'cursor': cursor,
    'item': item,
    'result': result?.name,
    'parent': parent,
    'data': data,
    'help': help,
    if (practiceOnly) 'practiceOnly': true,
  };
  factory StudyEvent.fromJson(Map j) => StudyEvent(
    j['id'],
    j['session'],
    j['index'],
    DateTime.parse(j['utc']),
    j['duration'],
    ActionKind.values.byName(j['kind']),
    Phase.values.byName(j['phase']),
    j['cursor'],
    item: j['item'] == null ? null : StudyItem.fromJson(j['item']),
    result: j['result'] == null ? null : Outcome.values.byName(j['result']),
    parent: j['parent'],
    data: j['data'],
    help: j['help'],
    practiceOnly: j['practiceOnly'] ?? false,
  );
}

class Session {
  final SessionPlan plan;
  final StudyEvent? last;
  Session(this.plan, [this.last]);
  int get cursor => last?.cursor ?? 0;
  int get next => (last?.sequence ?? -1) + 1;
  Phase get phase => last?.phase ?? Phase.planned;
}

abstract interface class AttemptLog {
  Future<void> begin(SessionPlan plan);
  Future<Session> resume(String id);
  Future<List<SessionPlan>> plans();
  Future<bool> appendOnce(StudyEvent event, {void Function()? afterInsert});
  Future<List<StudyEvent>> history();
  Future<void> close();
}

/// Check within the writer transaction, before changing either record.
bool admit(
  StudyEvent e,
  Session session,
  StudyEvent? existing,
  StudyEvent? parent,
  bool superseded,
) {
  if (existing != null) {
    if (jsonEncode(existing) != jsonEncode(e)) throw LogConflict();
    return false;
  }
  if (session.plan.id != e.session ||
      e.sequence != session.next ||
      (e.item != null &&
          !session.plan.items.any(
            (i) => jsonEncode(i) == jsonEncode(e.item),
          )) ||
      (e.parent != null &&
          (parent == null ||
              parent.session != e.session ||
              parent.result == null ||
              jsonEncode(parent.item) != jsonEncode(e.item) ||
              superseded))) {
    throw LogConflict();
  }
  return true;
}

class MemoryLog implements AttemptLog {
  final _sessions = <String, Session>{};
  final _rows = <String, StudyEvent>{};
  @override
  Future<void> begin(SessionPlan plan) async {
    final old = _sessions[plan.id];
    if (old != null && jsonEncode(old.plan) != jsonEncode(plan)) {
      throw LogConflict();
    }
    _sessions.putIfAbsent(plan.id, () => Session(plan));
  }

  @override
  Future<Session> resume(String id) async =>
      _sessions[id] ?? (throw LogConflict());
  @override
  Future<List<SessionPlan>> plans() async => [
    for (final s in _sessions.values) s.plan,
  ];
  @override
  Future<List<StudyEvent>> history() async => _rows.values.toList();
  @override
  Future<void> close() async {}
  @override
  Future<bool> appendOnce(StudyEvent e, {void Function()? afterInsert}) async {
    final s = _sessions[e.session] ?? (throw LogConflict());
    if (!admit(
      e,
      s,
      _rows[e.id],
      _rows[e.parent],
      _rows.values.any((r) => r.parent == e.parent),
    )) {
      return false;
    }
    afterInsert?.call();
    _rows[e.id] = e;
    _sessions[e.session] = Session(s.plan, e);
    return true;
  }
}

/// Preserve the position, help and timing of the original attempt on correction.
Iterable<StudyEvent> effectiveAttempts(Iterable<StudyEvent> rows) {
  final roots = <String, String>{}, effective = <String, StudyEvent>{};
  for (final e in rows) {
    if (e.result == null) continue;
    if (e.parent == null) {
      roots[e.id] = e.id;
      effective[e.id] = e;
      continue;
    }
    final root = roots[e.parent] ?? (throw LogConflict());
    roots[e.id] = root;
    final base = effective[root]!;
    effective[root] = StudyEvent(
      base.id,
      base.session,
      base.sequence,
      base.utc,
      base.durationMs,
      base.kind,
      e.phase,
      base.cursor,
      item: base.item,
      result: e.result,
      data: base.data,
      help: base.help || e.help,
      practiceOnly: base.practiceOnly || e.practiceOnly,
    );
  }
  return effective.values;
}

Map<Observation, List<StudyEvent>> observations(
  Iterable<StudyEvent> history,
  Iterable<SessionPlan> plans,
) {
  final owners = {for (final p in plans) p.id: p.owner};
  final result = <Observation, List<StudyEvent>>{};
  for (final e in effectiveAttempts(history)) {
    final owner = owners[e.session] ?? (throw LogConflict());
    result.putIfAbsent(e.item!.key(owner), () => []).add(e);
  }
  return result;
}
