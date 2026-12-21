import 'package:test/test.dart';
import 'package:learning_core/learning_core.dart';

void main() {
  final when = DateTime.utc(2026);
  List<FormAnswer> form(Exam e, int pass, {int days = 0}) => [
    for (var i = 0; i < 10; i++)
      FormAnswer(
        e,
        '${e.name}$i',
        when.add(Duration(days: days)),
        i < pass ? Outcome.pass : Outcome.unknown,
      ),
  ];
  test(
    'healthy unknown fails on held-out forms and each needs eight and a seven day gap',
    () {
      final a = form(Exam.a, 8);
      expect(
        assessForms([...a, ...form(Exam.b, 8, days: 7)]).verdict,
        FormVerdict.passed,
      );
      expect(
        assessForms([...a, ...form(Exam.b, 8, days: 6)]).verdict,
        FormVerdict.insufficient,
      );
      final low = assessForms([
        ...form(Exam.a, 9),
        ...form(Exam.b, 7, days: 7),
      ]);
      expect(low.verdict, FormVerdict.failed);
      expect(low.correct[Exam.b], 7);
    },
  );
  test(
    'tainted families are excluded with reasons, including across forms',
    () {
      final a = form(Exam.a, 10), b = form(Exam.b, 10, days: 7);
      final result = assessForms([
        ...a,
        ...b.take(6),
        FormAnswer(Exam.b, 'a0', b.last.at, Outcome.pass),
        for (final flag in [
          EvidenceFlag.helped,
          EvidenceFlag.technical,
          EvidenceFlag.revealed,
        ])
          FormAnswer(Exam.b, flag.name, b.last.at, Outcome.pass, flag: flag),
      ]);
      expect(result.verdict, FormVerdict.insufficient);
      expect(result.excluded[EvidenceFlag.repeat], 1);
      expect(result.excluded[EvidenceFlag.technical], 1);
      expect(result.assistanceRate, 1 / 20);
    },
  );
}
