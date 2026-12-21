import 'history.dart';
import 'workshop.dart';

typedef AttestedForm = ({PageCitation active, PageCitation passive});
typedef AttestedTable = ({
  VerbTable table,
  PageCitation pattern,
  Map<String, AttestedForm> forms,
  List<PageCitation> derivatives,
});
typedef AttestedContrast = ({
  Contrast item,
  PageCitation before,
  PageCitation after,
  PageCitation explanation,
});

/// Personal research material only. Reference matching is not editorial review.
class WorkshopSources {
  final List<AttestedTable> tables;
  final List<AttestedContrast> contrasts;
  WorkshopSources._(this.tables, this.contrasts);
  factory WorkshopSources.read(Map data, Map<String, LocalBook> sources) {
    Never invalid() => throw const FormatException('invalid workshop evidence');
    PageCitation read(Object? input) {
      if (input is! Map || input['page'] is! int || input['start'] is! int) {
        invalid();
      }
      return PageCitation.read(input, sources);
    }

    String location(PageCitation c) => '${c.book.edition}/${c.page}/${c.start}';
    if (data['version'] != 1 ||
        data['paradigms'] is! List ||
        data['contrasts'] is! List) {
      invalid();
    }
    final tables = <AttestedTable>[];
    for (final paradigm in data['paradigms']) {
      if (paradigm is! Map ||
          paradigm['forms'] is! List ||
          paradigm['derivatives'] is! List) {
        invalid();
      }
      final pattern = read(paradigm['pattern']);
      final forms = <String, AttestedForm>{};
      for (final row in paradigm['forms']) {
        if (row is! Map) invalid();
        final slot = row['slot'];
        if (slot is! String ||
            slot.trim().isEmpty ||
            slot != slot.trim() ||
            forms.containsKey(slot)) {
          invalid();
        }
        forms[slot] = (
          active: read(row['active']),
          passive: read(row['passive']),
        );
      }
      final derivatives = [for (final d in paradigm['derivatives']) read(d)];
      if (derivatives.isEmpty) invalid();
      final table = VerbTable(
        pattern.quote,
        forms.map((s, v) => MapEntry(s, v.active.quote)),
        forms.map((s, v) => MapEntry(s, v.passive.quote)),
        derivatives.map((c) => c.quote).toList(),
        location(pattern),
      );
      tables.add((
        table: table,
        pattern: pattern,
        forms: Map.unmodifiable(forms),
        derivatives: List.unmodifiable(derivatives),
      ));
    }
    final contrasts = <AttestedContrast>[];
    for (final row in data['contrasts']) {
      if (row is! Map) invalid();
      final type = Rhetoric.values.firstWhere(
        (r) => r.name == row['type'],
        orElse: invalid,
      );
      final before = read(row['before']),
          after = read(row['after']),
          explanation = read(row['explanation']);
      final item = Contrast(
        type,
        before.quote,
        after.quote,
        explanation.quote,
        location(explanation),
      );
      contrasts.add((
        item: item,
        before: before,
        after: after,
        explanation: explanation,
      ));
    }
    if (tables.isEmpty && contrasts.isEmpty) invalid();
    return WorkshopSources._(
      List.unmodifiable(tables),
      List.unmodifiable(contrasts),
    );
  }
}
