import 'dart:convert';

Never _invalid(String field) =>
    throw FormatException('Invalid lesson field: $field');
String _text(Object? value, String field) {
  if (value is! String || value.trim().isEmpty || value != value.trim()) {
    _invalid(field);
  }
  return value;
}

List<String> _list(Object? value, String field) {
  if (value is! List) _invalid(field);
  final items = value.map((e) => _text(e, field)).toSet();
  if (items.length != value.length) _invalid(field);
  return List.unmodifiable(items);
}

sealed class AnswerKey {}

final class ChoiceKey extends AnswerKey {
  final Map<String, String> options, feedback;
  final List<String> accepted;
  ChoiceKey._(this.options, this.feedback, this.accepted);
  factory ChoiceKey.parse(Map row) {
    final options = <String, String>{}, feedback = <String, String>{};
    final choices = row['choices'], responses = row['feedback'];
    if (choices is! List ||
        choices.length < 2 ||
        responses is! Map ||
        responses.length != choices.length ||
        row.containsKey('rubric')) {
      _invalid('choices');
    }
    for (final c in choices) {
      if (c is! Map) _invalid('choice');
      final id = _text(c['id'], 'choice.id'),
          text = _text(c['text'], 'choice.text');
      if (options.containsKey(id) || options.containsValue(text)) {
        _invalid('duplicate choice');
      }
      options[id] = text;
      feedback[id] = _text(responses[id], 'feedback');
    }
    final accepted = _list(row['accept'], 'accept');
    if (accepted.isEmpty ||
        !accepted.every(options.containsKey) ||
        accepted.length == options.length) {
      _invalid('accept');
    }
    return ChoiceKey._(
      Map.unmodifiable(options),
      Map.unmodifiable(feedback),
      accepted,
    );
  }
}

final class ProductionRubric extends AnswerKey {
  final Map<String, String> dimensions;
  ProductionRubric._(this.dimensions);
  factory ProductionRubric.parse(Map row) {
    final r = row['rubric'];
    if (r is! Map ||
        r.length != 4 ||
        ['accept', 'choices', 'feedback'].any(row.containsKey)) {
      _invalid('rubric');
    }
    return ProductionRubric._(
      Map.unmodifiable({
        for (final k in ['intent', 'clarity', 'structure', 'register'])
          k: _text(r[k], k),
      }),
    );
  }
}

enum Exam { a, b }

final class Lesson {
  final String _json;
  late final Map<String, dynamic> _fields = toJson();
  final AnswerKey answers;
  final List<String> prereqs;
  Lesson._(this._json, this.answers, this.prereqs);
  Map<String, dynamic> toJson() => jsonDecode(_json);
  String get id => _fields['id'];
  int get rev => _fields['rev'];
  String get split => _fields['split'];
  String get family => _fields['family'];
  String get instruction => _fields['instruction'];
  String get hint => _fields['hint'];
  int get seconds => _fields['seconds'];

  /// Structural checks only. A released item still needs an authorized pack.
  factory Lesson.parse(Map<String, dynamic> row, {bool development = false}) {
    for (final k
        in 'id status register locale goal family instruction hint skill source unit kind split concept_id sense_id direction review_policy'
            .split(' ')) {
      _text(row[k], k);
    }
    for (final k in ['rev', 'rubric_rev', 'seconds']) {
      if (row[k] is! int || row[k] <= 0) _invalid(k);
    }
    final prereqs = _list(row['prereqs'], 'prereqs');
    if (prereqs.contains(row['id'])) _invalid('prereqs');
    if (row['locale'] != 'fa' ||
        row['requires_audio'] is! bool ||
        !['teach', 'practice', 'A', 'B'].contains(row['split'])) {
      _invalid('metadata');
    }
    if (!['draft', 'checked', 'reviewed', 'released'].contains(row['status']) ||
        row['production'] is! bool ||
        !row.containsKey('review')) {
      _invalid('status');
    }
    if (!development ||
        row['production'] == true ||
        row['status'] == 'released') {
      final review = row['review'];
      if (row['production'] != true ||
          row['status'] != 'released' ||
          row['source'] == 'original-demo' ||
          review is! Map) {
        _invalid('release');
      }
      for (final k in ['role', 'date', 'reason', 'reference']) {
        _text(review[k], k);
      }
      if (DateTime.tryParse(review['date']) == null) _invalid('review.date');
      for (final k in [
        'example',
        'common_error',
        'transfer',
        'pass_rule',
        'production_task',
      ]) {
        _text(row[k], k);
      }
      if (row['requires_audio']) _text(row['audio_id'], 'audio_id');
    }
    final key = switch (row['kind']) {
      'single-choice' => ChoiceKey.parse(row),
      'free-production' => ProductionRubric.parse(row),
      _ => _invalid('kind'),
    };
    return Lesson._(jsonEncode(row), key, prereqs);
  }
}

class QuestionBank {
  final List<Lesson> _items;
  QuestionBank(Iterable<Lesson> lessons) : _items = List.unmodifiable(lessons) {
    final ids = <String>{};
    final splits = <String, String>{};
    for (final item in _items) {
      if (!ids.add(item.id)) _invalid('duplicate id');
      final stimulus = item.instruction.replaceAll(RegExp(r'\s+'), ' ');
      for (final key in ['family:${item.family}', 'prompt:$stimulus']) {
        if (splits.putIfAbsent(key, () => item.split) != item.split) {
          _invalid('split leakage');
        }
      }
    }
  }
  Iterable<Lesson> get practice => _items.where((l) => l.split == 'practice');
  Iterable<Lesson> get teaching => _items.where((l) => l.split == 'teach');
  Iterable<Lesson> form(Exam exam) =>
      _items.where((l) => l.split == exam.name.toUpperCase());
}
