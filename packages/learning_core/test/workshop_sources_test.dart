import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

void main() {
  final id = 'f' * 64;
  final book = LocalBook.fromJson({
    'version': 1,
    'edition': id,
    'pages': [
      for (final word in ['V1', 'P1', 'D', 'A', 'B', 'E', 'W', 'P2', 'V2'])
        {'raw': word, 'image': ''},
    ],
  });
  Map<String, dynamic> ref(int n) => {
    'edition': id,
    'page': n,
    'start': 0,
    'quote': book.page(n).raw,
  };
  Map<String, dynamic> project() => {
    'version': 1,
    'paradigms': [
      {
        'pattern': ref(7),
        'forms': [
          {'slot': 'one', 'active': ref(1), 'passive': ref(2)},
          {'slot': 'two', 'active': ref(9), 'passive': ref(8)},
        ],
        'derivatives': [ref(3)],
      },
    ],
    'contrasts': [
      for (final r in Rhetoric.values)
        {
          'type': r.name,
          'before': ref(4),
          'after': ref(5),
          'explanation': ref(6),
        },
    ],
  };
  WorkshopSources read(Map data) => WorkshopSources.read(data, {id: book});
  test(
    'local paradigms and rhetoric are backed by retrievable spans on both sides',
    () {
      final lab = read(project());
      final p = lab.tables.single;
      expect(p.table.active['two'], 'V2');
      expect(p.table.passive['two'], 'P2');
      expect(p.derivatives.single.quote, 'D');
      expect(p.table.derivatives, ['D']);
      expect(lab.contrasts.map((x) => x.item.technique), Rhetoric.values);
      expect(lab.contrasts.first.explanation.pageText, 'E');
      expect(lab.contrasts.first.before.quote, 'A');
      expect(lab.contrasts.first.after.quote, 'B');
    },
  );
  test(
    'invalid source, duplicate form, empty corpus and missing contrast fail closed',
    () {
      for (final mutate in [
        (Map j) => j['contrasts'][0]['explanation']['quote'] = 'wrong',
        (Map j) => j['contrasts'][0]['after'] = ref(4),
        (Map j) => j['paradigms'][0]['forms'][1]['slot'] = 'one',
        (Map j) => j['paradigms'][0]['derivatives'] = [],
        (Map j) =>
            j['paradigms'][0]['forms'][1]['passive']['edition'] = '0' * 64,
        (Map j) => j
          ..['paradigms'] = []
          ..['contrasts'] = [],
      ]) {
        final data = project();
        mutate(data);
        expect(() => read(data), throwsFormatException);
      }
    },
  );
}
