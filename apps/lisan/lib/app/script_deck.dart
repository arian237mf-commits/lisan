import 'dart:convert';
import 'package:learning_core/learning_core.dart';

/// Extra restrictions for this visual draft, on top of the shared lesson schema.
List<Lesson> parseScript(String source) {
  final rows = jsonDecode(source) as List;
  final items = rows
      .map((row) => Lesson.parse(row, development: true))
      .toList();
  final bank = QuestionBank(items);
  final byId = {for (final l in items) l.id: l};
  final keys = <Observation>{};
  final done = <String>{};
  void visit(Lesson l, Set<String> path) {
    if (done.contains(l.id)) return;
    if (!path.add(l.id)) throw const FormatException('cycle');
    for (final id in l.prereqs) {
      final ref = byId[id];
      if (ref == null || ref.toJson()['day'] > l.toJson()['day']) {
        throw const FormatException('prerequisite');
      }
      visit(ref, path);
    }
    path.remove(l.id);
    done.add(l.id);
  }

  if (items.length < 6 || bank.practice.length != items.length) {
    throw const FormatException('draft size or split');
  }
  for (final l in items) {
    final j = l.toJson();
    final day = j['day'];
    final key = l.answers;
    if (day is! int ||
        day < 1 ||
        day > 2 ||
        !l.id.startsWith('L0.1.d$day.') ||
        j['unit'] != 'L0.1' ||
        j['status'] != 'draft' ||
        j['production'] != false ||
        j['review'] != null ||
        j['requires_audio'] != false ||
        j['teach'] is! String ||
        (j['teach'] as String).trim().isEmpty ||
        !['recognize', 'describe'].contains(j['direction']) ||
        key is! ChoiceKey ||
        key.accepted.length != 1 ||
        key.options.containsKey('?') ||
        !keys.add(StudyItem.lesson(l, 'starter-dev').key('local'))) {
      throw const FormatException('draft activity');
    }
    final answer = key.options[key.accepted.single]!;
    final normalized = l.instruction
        .replaceAll(RegExp(r'[\u200b-\u200f\u2066-\u2069]'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (RegExp(
          '(?:^|[^ا-ی])${RegExp.escape(answer)}(?:[^ا-ی]|\$)',
        ).hasMatch(normalized) ||
        normalized.contains('پاسخ صحیح') ||
        normalized.contains('گزینهٔ درست ')) {
      throw const FormatException('answer in question');
    }
    visit(l, {});
  }
  return List.unmodifiable(items);
}
