import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'hard cycles rejected; semantic cycles allowed and bounded, sources mandatory',
    () {
      final g = Lexicon();
      for (final id in ['A', 'B', 'C', 'D']) {
        g.add(Entry(id, NodeKind.sense, id, 'source', {}));
      }
      g.link('A', 'B', Link.prerequisite, 'one');
      g.link('B', 'C', Link.prerequisite, 'two');
      expect(
        () => g.link('C', 'A', Link.prerequisite, 'x'),
        throwsFormatException,
      );
      expect(() => g.link('C', 'A', Link.sameSense, ''), throwsFormatException);
      g.link('C', 'A', Link.sameSense, 'three');
      g.link('C', 'D', Link.attested, 'four');
      expect(g.near('A').map((n) => n.id), ['B', 'C']);
      expect(g.near('A', depth: 1).map((n) => n.id), ['B']);
    },
  );
  test('search every lexical field and provenance without mutating marks', () {
    final g = Lexicon();
    final data = {for (final k in Detail.values) k: 'value-${k.name}'};
    g.add(Entry('id', NodeKind.lexeme, 'بَ', 'fixture', data));
    for (final k in Detail.values) {
      expect(g.search(data[k]!).single.id, 'id');
    }
    expect(g.search('fixture').single.label, 'بَ');
    expect(g.search('ب').single.label, 'بَ');
  });
}
