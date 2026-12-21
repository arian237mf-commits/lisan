import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

void main() {
  test('time budget changes only in the selected local profile', () {
    final mine = MemoryBudget(), other = MemoryBudget();
    expect(mine.current.minutes, 60);
    mine.select(Budget.short);
    expect(mine.current.minutes, 15);
    expect(other.current, Budget.normal);
  });
}
