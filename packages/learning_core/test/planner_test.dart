import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

void main() {
  test('60 and 15, memorization remains inside Quran', () {
    expect(DayPlan(Budget.normal).minutes, [20, 15, 15, 10]);
    expect(DayPlan(Budget.short).minutes, [5, 4, 3, 3]);
    expect(
      DayPlan(Budget.normal, memorize: true).minutes.reduce((a, b) => a + b),
      60,
    );
    expect(DayPlan(Budget.short).memorize, isFalse);
  });
  test(
    'exact ten-minute pack, rights, media, duplicates, cooldown and prerequisites',
    () {
      final a = Activity('a', 'a', 300, .7, licensed: true);
      final choices = [
        Activity('six', 'six', 360, .9, licensed: true),
        a,
        a,
        Activity('b', 'b', 300, .7, licensed: true),
        Activity('invalid', 'x', 1, 5),
        Activity('needs', 'y', 1, 6, licensed: true, requires: {'locked'}),
        Activity('missing', 'z', 1, 9, licensed: true, mediaReady: false),
        Activity('repeat', 'a', 300, .6, licensed: true),
      ];
      expect(Planner.plan(choices, 10).map((a) => a.id), ['a', 'b']);
      expect(Planner.plan([a, a], 10), hasLength(1));
      expect(
        Planner.plan([Activity('long', 'x', 301, .9, licensed: true)], 5),
        isEmpty,
      );
      expect(
        Planner.plan([
          Activity('z', 'x', 300, .7, licensed: true),
          a,
        ], 5).single.id,
        'a',
      );
    },
  );
}
