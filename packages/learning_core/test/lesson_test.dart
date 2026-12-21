import 'dart:convert';
import 'dart:io';
import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

void main() {
  final sample =
      jsonDecode(File('../../spec/lesson.json').readAsStringSync())
          as Map<String, dynamic>;
  Lesson demo([Map<String, dynamic> patch = const {}]) =>
      Lesson.parse({...sample, ...patch}, development: true);
  test('open development lesson, never release demo', () {
    expect(demo().answers, isA<ChoiceKey>());
    expect(() => Lesson.parse(sample), throwsFormatException);
    expect(
      () => Lesson.parse({
        ...sample,
        'status': 'released',
        'production': true,
        'review': 'yes',
      }),
      throwsFormatException,
    );
  });
  test('mandatory fields and invalid keys rejected', () {
    for (final k in sample.keys) {
      final row = {...sample}..remove(k);
      expect(
        () => Lesson.parse(row, development: true),
        throwsFormatException,
        reason: k,
      );
    }
    for (final patch in <Map<String, dynamic>>[
      {'id': ' '},
      {'seconds': 0},
      {'rev': 1.2},
      {
        'prereqs': ['x', 'x'],
      },
      {'accept': []},
      {
        'accept': [''],
      },
      {
        'accept': ['a', 'a'],
      },
      {
        'accept': ['d'],
      },
      {
        'choices': [sample['choices'][0], sample['choices'][0]],
      },
      {'feedback': {}},
      {'split': 'unlisted'},
      {'kind': 'free-production'},
      {'register': ' '},
      {'rubric_rev': 0},
      {'locale': 'en'},
    ]) {
      expect(
        () => demo(patch),
        throwsFormatException,
        reason: patch.toString(),
      );
    }
  });
  test('production uses rubric rather than choice ids', () {
    final free =
        {
            ...sample,
            'kind': 'free-production',
            'rubric': {
              for (final k in ['intent', 'clarity', 'structure', 'register'])
                k: 'معیار آزمایشی',
            },
          }
          ..remove('choices')
          ..remove('accept')
          ..remove('feedback');
    expect(
      Lesson.parse(free, development: true).answers,
      isA<ProductionRubric>(),
    );
    expect(
      () => Lesson.parse({...free, 'rubric': {}}, development: true),
      throwsFormatException,
    );
  });
  test('reserve families before derivation, even across A and B', () {
    final a = demo({'id': 'a', 'split': 'A', 'instruction': 'فرم اول'});
    expect(() => QuestionBank([demo(), a]), throwsFormatException);
    expect(
      () => QuestionBank([
        a,
        demo({'split': 'B'}),
      ]),
      throwsFormatException,
    );
    expect(
      () => QuestionBank([
        a,
        demo({'instruction': 'فرم اول', 'family': 'other'}),
      ]),
      throwsFormatException,
    );
    expect(() => QuestionBank([demo(), demo()]), throwsFormatException);
    final bank = QuestionBank([
      a,
      demo({'family': 'new'}),
    ]);
    expect(bank.practice.single.id, sample['id']);
    expect(bank.form(Exam.a).single.id, 'a');
    expect(bank.form(Exam.b), isEmpty);
  });
}
