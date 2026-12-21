import 'journal.dart';
import 'lesson.dart';
import 'mastery.dart';

enum FormVerdict { insufficient, failed, passed }

/// Only for previously authorized, held-out forms of the same target.
/// Practice events cannot be supplied as form answers.
class FormAnswer {
  final Exam form;
  final String family;
  final DateTime at;
  final Outcome result;
  final EvidenceFlag? flag;
  FormAnswer(this.form, this.family, this.at, this.result, {this.flag}) {
    if (family.trim().isEmpty || !at.isUtc) throw const FormatException('form');
  }
}

typedef FormReport = ({
  FormVerdict verdict,
  Map<Exam, int> correct,
  Map<EvidenceFlag, int> excluded,
  double? assistanceRate,
});

FormReport assessForms(List<FormAnswer> attempts) {
  final excluded = <EvidenceFlag, int>{};
  final families = <String>{};
  final groups = {for (final e in Exam.values) e: <FormAnswer>[]};
  for (final a in attempts) {
    final fresh = families.add(a.family);
    final reason =
        a.flag ??
        (!fresh
            ? EvidenceFlag.repeat
            : a.result == Outcome.partial
            ? EvidenceFlag.incomplete
            : null);
    if (reason != null) {
      excluded.update(reason, (n) => n + 1, ifAbsent: () => 1);
    } else if (groups[a.form]!.length < 10) {
      groups[a.form]!.add(a);
    }
  }
  final correct = {
    for (final e in Exam.values)
      e: groups[e]!.where((a) => a.result == Outcome.pass).length,
  };
  var verdict = FormVerdict.insufficient;
  if (groups.values.every((g) => g.length == 10)) {
    final end = groups[Exam.a]!
        .map((a) => a.at)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    final start = groups[Exam.b]!
        .map((a) => a.at)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    if (start.difference(end) >= const Duration(days: 7)) {
      verdict = correct.values.every((n) => n >= 8)
          ? FormVerdict.passed
          : FormVerdict.failed;
    }
  }
  return (
    verdict: verdict,
    correct: correct,
    excluded: excluded,
    assistanceRate: attempts.isEmpty
        ? null
        : (excluded[EvidenceFlag.helped] ?? 0) / attempts.length,
  );
}
