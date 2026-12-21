import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

void main() {
  const agent = Noun('S', 'S-obj', 'sg', 'جایگاه یک');
  const other = Noun('T', 'T-obj', 'alt', 'جایگاه دو');
  const patient = Noun('O', 'O-obj', 'sg', 'جایگاه سه');
  final verb = VerbTable(
    'pattern',
    {'sg': 'V', 'alt': 'V2'},
    {'sg': 'P', 'alt': 'P2'},
    ['derived'],
    'fixture:1',
  );
  final form = Clause(
    verb,
    agent,
    patient,
    'fixture:2',
    translation: 'جایگاه یک',
  );
  test(
    'change agent reselects agreement; passive promotes patient and explains role',
    () {
      expect(form.words, ['V', 'S', 'O-obj']);
      expect(form.changeSubject(other).words, ['V2', 'T', 'O-obj']);
      expect(form.passive().words, ['P', 'O']);
      expect(form.passive().tree[1].role, Relation.deputy);
      expect(form.passive().tree[1].reason, isNotEmpty);
      expect(form.tree[2].parent, 0);
      expect(
        () => form.changeSubject(const Noun('Q', 'q', 'absent', 'q')).words,
        throwsStateError,
      );
    },
  );
  test(
    'table overrides, alternative parses, translation both directions, sourced corrections',
    () {
      final irregular = VerbTable(
        'other',
        {'sg': 'unpredictable'},
        {'sg': 'irregular'},
        ['d'],
        'fixture:3',
      );
      final variant = Clause(
        irregular,
        agent,
        patient,
        'fixture:4',
        translation: 'جایگاه یک',
      );
      expect(variant.passive().words.first, 'irregular');
      final lab = Workshop([form, variant]);
      expect(lab.translate('V S O-obj'), contains('جایگاه یک'));
      expect(lab.translate(form.translation!), contains('V S O-obj'));
      expect(lab.check('unpredictable S O-obj').valid, isTrue);
      expect(lab.check('V T O-obj').corrections, contains('V S O-obj'));
      expect(lab.check('V T O-obj').sources, contains('fixture:2'));
      expect(Rhetoric.values, hasLength(9));
      expect(
        () => Contrast(Rhetoric.ellipsis, 'X', 'Y', 'why', ''),
        throwsFormatException,
      );
    },
  );
}
