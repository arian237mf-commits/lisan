import 'dart:convert';
import 'journal.dart';

enum EvidenceFlag {
  technical,
  disputed,
  invalidKey,
  unavailable,
  ambiguous,
  revealed,
  helped,
  incomplete,
  repeat,
  unknown,
  practiceOnly,
}

enum Mistake {
  sound,
  script,
  meaning,
  morphology,
  syntax,
  context,
  tone,
  transfer,
  question,
  unclassified,
}

typedef Profile = ({Observation key, String? sound});
typedef ErrorEntry = ({String eventId, DateTime when, Mistake category});

/// Derived, uncalibrated count. No evidence and a failed attempt are distinct.
class Mastery {
  final List<StudyEvent> _accepted = [];
  final Map<String, EvidenceFlag> _skipped = {};
  final List<ErrorEntry> _errors = [];
  List<StudyEvent> get accepted => List.unmodifiable(_accepted);
  Map<String, EvidenceFlag> get skipped => Map.unmodifiable(_skipped);
  List<ErrorEntry> get errors => List.unmodifiable(_errors);
  int get samples => _accepted.length;
  (int, int)? get score =>
      samples == 0 ? null : (1 + samples - _errors.length, 2 + samples);

  static Map<Profile, Mastery> replay(
    Iterable<StudyEvent> journal,
    Iterable<SessionPlan> plans, {
    Map<String, EvidenceFlag> flags = const {},
    Map<String, Mistake> errors = const {},
    Map<String, String> sounds = const {},
  }) {
    final rows = <String, StudyEvent>{};
    for (final e in journal) {
      final old = rows.putIfAbsent(e.id, () => e);
      if (!identical(old, e) && jsonEncode(old) != jsonEncode(e)) {
        throw LogConflict();
      }
    }
    final owners = {for (final p in plans) p.id: p.owner};
    final corrected = {for (final e in effectiveAttempts(rows.values)) e.id: e};
    final profiles = <Profile, Mastery>{};
    final blocked = <(String, String)>{};
    final seen = <(String, String, Observation)>{};
    for (final row in rows.values) {
      if (row.kind != ActionKind.hint && row.kind != ActionKind.attempt) {
        continue;
      }
      final item = row.item!;
      final family = (row.session, item.family);
      if (row.kind == ActionKind.hint) {
        blocked.add(family);
        continue;
      }
      final e = corrected[row.id]!;
      final key = item.key(owners[e.session] ?? (throw LogConflict()));
      final profile = (key: key, sound: sounds[e.id]);
      final view = profiles.putIfAbsent(profile, Mastery.new);
      EvidenceFlag? reason = flags[e.id];
      if (e.practiceOnly) reason ??= EvidenceFlag.practiceOnly;
      if (e.help ||
          reason == EvidenceFlag.revealed ||
          reason == EvidenceFlag.helped) {
        blocked.add(family);
      }
      if (blocked.contains(family)) reason ??= EvidenceFlag.helped;
      if (e.result == Outcome.partial) reason ??= EvidenceFlag.incomplete;
      if (e.result == Outcome.unknown) reason ??= EvidenceFlag.unknown;
      if (reason == null && !seen.add((e.session, item.family, key))) {
        reason = EvidenceFlag.repeat;
      }
      if (reason != null) {
        view._skipped[e.id] = reason;
        continue;
      }
      view._accepted.add(e);
      if (e.result == Outcome.fail) {
        view._errors.add((
          eventId: e.id,
          when: e.utc,
          category: errors[e.id] ?? Mistake.unclassified,
        ));
      }
    }
    return profiles;
  }
}
