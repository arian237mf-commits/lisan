part of 'practice.dart';

extension VisualPath on Practice {
  Map<String, dynamic> meta(int i) => lessons[i].toJson();
  int dayOf(int i) => meta(i)['day'];
  int get day => state['day'] ?? dayOf(index);
  List<int> get days =>
      (lessons.map((l) => l.toJson()['day'] as int).toSet().toList()..sort());
  bool get legacy =>
      state['legacy'] == true ||
      lessons.every((l) => l.toJson()['starter'] == true);
  bool get recovering => state['mode'] == 'recovery';
  int get first => sequence.firstWhere((i) => lessons[i].prereqs.isEmpty);

  List<int> group(int d, {bool starter = false}) => sequence
      .where((i) => starter ? meta(i)['starter'] == true : dayOf(i) == d)
      .toList();
  List<int> get route => group(day, starter: legacy);
  int get answered =>
      route.where((i) => results.containsKey(lessons[i].id)).length;
  bool get dayDone => answered == route.length;
  int get position => route.indexOf(index) + 1;
  int? get nextDay => days
      .where((d) => group(d).any((i) => !results.containsKey(lessons[i].id)))
      .firstOrNull;
  String topic(int d) => meta(group(d).first)['topic'];
  int get dayMs =>
      legacy ? elapsed : elapsed - (state['dayStart'] as int? ?? 0);
  bool get hasRecovery => recovery.isNotEmpty;
  DateTime? get nextWake => [nextDue, nextRecovery].nonNulls.fold<DateTime?>(
    null,
    (a, b) => a == null || b.isBefore(a) ? b : a,
  );
  Map<String, dynamic> get question => current.toJson();
  List get pieces => question['pieces'] ?? const [];
  String? get piece => state['piece'];

  // Only explicit teaching and completed historical attempts unlock prerequisites.
  Set<String> taught(Map s) => {
    ...?(s['introduced'] as List?)?.cast<String>(),
    ...?(s['results'] as Map?)?.keys.cast<String>(),
  };
  bool eligible(int i, Map s) {
    final known = taught(s);
    bool ready(int n) => lessons[n].prereqs.every(
      (ref) => known.contains(ref) && ready(byId[ref]!),
    );
    return ready(i);
  }

  int prerequisite(int i, Map s) {
    for (final ref in lessons[i].prereqs) {
      final p = byId[ref]!;
      if (!eligible(p, s) || !taught(s).contains(ref)) {
        return prerequisite(p, s);
      }
    }
    return i;
  }

  int? destination({required bool switching}) {
    final order = route;
    final start = order.indexOf(index);
    for (var n = 1; n <= order.length; n++) {
      final i = order[(start + n) % order.length];
      if (i == index || !eligible(i, state)) continue;
      if (switching || !results.containsKey(lessons[i].id)) return i;
    }
    return null;
  }

  void move(Map<String, dynamic> target, int candidate, {bool home = false}) {
    final i = prerequisite(candidate, target);
    final id = lessons[i].id;
    target['id'] = id;
    target['day'] = dayOf(i);
    target['answer'] = target['answers']?[id];
    target['hint'] = (target['hints'] as List? ?? []).contains(id);
    target['explain'] = false;
    target.remove('piece');
    final taughtIds = taught(target);
    if (home || meta(i)['coveredByIntro'] == true) taughtIds.add(id);
    target['introduced'] = taughtIds.toList();
    target['screen'] = taughtIds.contains(id) ? 'lesson' : 'teach';
  }

  String get tip {
    final i = route.firstWhere(
      (i) => results[lessons[i].id] != 'independent',
      orElse: () => route.last,
    );
    return lessons[i].hint;
  }

  String report(int i) {
    final l = lessons[i];
    final info = state['detail']?[l.id];
    if (info == null) {
      return '${meta(i)['goal']} · جزئیات در نسخهٔ قبلی ثبت نشده است.';
    }
    const names = {'unknown': 'نمی‌دانم', 'pass': 'درست', 'fail': 'نادرست'};
    const reasons = {
      'assisted': 'راهنما یا توضیح خواسته شد',
      'related': 'پرسش هم‌خانواده بود',
      'corrected': 'تکرار پس از بازخورد',
      'independent': 'تلاش مستقل ثبت شد',
      'unknown': 'پاسخ قابل سنجش نبود',
    };
    final after = info['tries'] > 1
        ? ' · آخرین تلاش ${names[info['last']]}'
        : '';
    final correction = info['fixed'] == true
        ? ' · اصلاح شد، تکرار امتیاز مستقل ندارد'
        : '';
    final request = info['asked'] == true && info['reason'] != 'assisted'
        ? ' · راهنما یا توضیح خواسته شد'
        : '';
    return '${meta(i)['goal']}\nاولین تلاش ${names[info['first']]}$after$correction · ${reasons[info['reason']]}$request';
  }
}

void _record(
  Map<String, dynamic> target,
  String id,
  Outcome outcome,
  String choice,
  bool helped,
) {
  final records = Map<String, String>.from(target['results'] ?? {});
  final details = Map<String, dynamic>.from(target['detail'] ?? {});
  final old = details[id];
  final asked = (target['asked'] as List? ?? []).contains(id);
  final reason = asked
      ? 'assisted'
      : old != null
      ? 'corrected'
      : helped
      ? 'related'
      : outcome == Outcome.unknown
      ? 'unknown'
      : 'independent';
  final prior = records[id];
  final successful = prior != null && !['failed', 'unknown'].contains(prior);
  final corrected =
      old != null && old['first'] != 'pass' && outcome == Outcome.pass;
  details[id] = {
    'first': old?['first'] ?? outcome.name,
    'last': outcome.name,
    'tries': (old?['tries'] ?? 0) + 1,
    'reason': old?['reason'] ?? reason,
    'asked': asked,
    'fixed': corrected || old?['fixed'] == true,
  };
  if (!successful) {
    if (outcome == Outcome.pass) {
      records[id] = reason;
    } else if (choice == '?' || outcome == Outcome.unknown) {
      records.putIfAbsent(id, () => 'unknown');
    } else {
      records[id] = 'failed';
    }
  }
  target['results'] = records;
  target['detail'] = details;
}

class RecoveryQueue {
  final Map<String, DateTime> _waiting = {};
  final Set<String> cleared = {};
  void replay(
    Iterable<StudyEvent> history,
    Map<String, EvidenceFlag> flags,
    Set<String> scheduled,
  ) {
    _waiting.clear();
    cleared.clear();
    for (final e in effectiveAttempts(history)) {
      final item = e.item!;
      if (item.pack != 'starter-dev' ||
          scheduled.contains(item.id) ||
          flags.containsKey(e.id)) {
        continue;
      }
      final id = item.id;
      if (e.practiceOnly && !e.help && e.result == Outcome.pass) {
        _waiting.remove(id);
        cleared.add(id);
      } else if (e.practiceOnly || e.result == Outcome.unknown || e.help) {
        // Feedback and edits in the same exercise do not undo a first pass.
        if (cleared.contains(id)) continue;
        final at = e.utc.add(const Duration(days: 1));
        if (e.practiceOnly) _waiting[id] = at;
        _waiting.putIfAbsent(id, () => at);
      }
    }
  }

  DateTime? at(String id) => _waiting[id];
}
