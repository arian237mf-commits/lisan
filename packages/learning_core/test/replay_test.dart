import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

StudyItem target([String skill = 'read', String direction = 'recognize']) =>
    StudyItem(
      'letter',
      'demo',
      1,
      'ba',
      'shape',
      'shared',
      skill,
      direction,
      1,
      'family',
    );
StudyEvent attempt(
  int i, {
  String? session,
  StudyItem? item,
  bool help = false,
  Outcome result = Outcome.pass,
  ActionKind kind = ActionKind.attempt,
  String? parent,
}) => StudyEvent(
  'e$i',
  session ?? 's$i',
  i,
  DateTime.utc(2026, 1, 1 + i),
  10,
  kind,
  Phase.graded,
  0,
  item: item ?? target(),
  result: kind == ActionKind.hint ? null : result,
  help: help,
  parent: parent,
);
List<SessionPlan> plans(Iterable<StudyEvent> events) => [
  for (final e in events)
    SessionPlan(e.session, 'owner', 'UTC', '0.1', 3, [e.item!]),
];

void main() {
  test(
    '3 correct, 1 failure, hint, unknown, defect, technical, replay, help and incomplete',
    () {
      final rows = [
        attempt(0),
        attempt(1),
        attempt(2),
        attempt(3, result: Outcome.fail),
        attempt(4, help: true),
        attempt(5, result: Outcome.unknown),
        attempt(6),
        attempt(7),
        attempt(8, result: Outcome.partial),
        attempt(9, session: 's3'),
        attempt(0),
      ];
      final m = Mastery.replay(
        rows,
        plans(rows),
        flags: {'e6': EvidenceFlag.technical, 'e7': EvidenceFlag.disputed},
        errors: {'e3': Mistake.script},
      );
      final view = m.values.single;
      expect(view.score, (4, 6));
      expect(view.samples, 4);
      expect(view.errors.single.category, Mistake.script);
      expect(view.skipped, hasLength(6));
    },
  );
  test(
    'pre-hint suppresses family, post-hint preserves first miss, correction changes outcome once',
    () {
      final rows = [
        attempt(0, kind: ActionKind.hint, help: true),
        attempt(1, session: 's0'),
        attempt(2, result: Outcome.fail),
        attempt(3, session: 's2', kind: ActionKind.hint, help: true),
      ];
      expect(Mastery.replay(rows, plans(rows)).values.single.score, (1, 3));
      rows.add(
        attempt(4, session: 's2', kind: ActionKind.supersede, parent: 'e2'),
      );
      expect(Mastery.replay(rows, plans(rows)).values.single.score, (2, 3));
      expect(
        Mastery.replay(
          rows,
          plans(rows),
          flags: {'e2': EvidenceFlag.invalidKey},
        ).values.single.score,
        isNull,
      );
    },
  );
  test('six skill profiles with independent phoneme dimensions', () {
    final rows = [
      for (final p in [
        'read',
        'listen',
        'speak',
        'write',
        'grammar',
        'pronounce',
      ].indexed)
        attempt(p.$1, item: target(p.$2)),
      attempt(6, item: target('pronounce')),
    ];
    final m = Mastery.replay(rows, plans(rows), sounds: {'e5': 'b', 'e6': 't'});
    expect(m.length, 7);
    expect(m.keys.map((k) => k.sound), containsAll(['b', 't']));
  });
}
