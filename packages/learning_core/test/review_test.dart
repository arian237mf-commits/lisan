import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';
import 'replay_test.dart' show target, attempt, plans;

void main() {
  test(
    'independent directions, due at UTC, zone change, repeat and resume',
    () {
      final a = attempt(0), b = attempt(1, item: target('read', 'produce'));
      final rows = [a, b, attempt(2), attempt(3)];
      final reviews = Review.replay(rows, plans(rows));
      expect(reviews.length, 2);
      expect(reviews.values.first.due, DateTime.utc(2026, 1, 6));
      expect(reviews.values.last.due, DateTime.utc(2026, 1, 3));
      final moved = [
        for (final p in plans(rows))
          SessionPlan(p.id, p.owner, 'UTC-10', p.version, p.seed, p.items),
      ];
      final restored = Review.replay([...rows, a], moved);
      expect(restored, reviews);
      expect(
        Review.replay([a], plans([a])).values.single.due,
        DateTime.utc(2026, 1, 2),
      );
    },
  );
  test('same due cycle advances once, failure resets, no assisted advance', () {
    final rows = [
      attempt(0),
      attempt(1),
      attempt(2, result: Outcome.fail),
      attempt(4, result: Outcome.fail),
      attempt(5, help: true),
    ];
    final review = Review.replay(rows, plans(rows)).values.single;
    expect(review.step, 0);
    expect(review.due, DateTime.utc(2026, 1, 6));
    expect(review.turns, 3);
  });
  test('retrieval contracts and missing audio', () {
    for (final kind in RecallKind.values) {
      expect(() => RecallCard(kind, {}), throwsFormatException);
      final card = RecallCard(kind, {
        for (final field in kind.requiredFields) field: 'value',
      });
      expect(card.canAssess(mediaPresent: false), !kind.media);
    }
    final a = attempt(0);
    expect(
      Review.replay(
        [a],
        plans([a]),
        cards: {
          'e0': RecallCard(RecallKind.audio, {
            'clip': 'test',
            'transcript': 'test',
            'answer': 'test',
          }),
        },
      ),
      isEmpty,
    );
    expect(
      Review.replay([a], plans([a]), flags: {'e0': EvidenceFlag.unavailable}),
      isEmpty,
    );
  });
}
