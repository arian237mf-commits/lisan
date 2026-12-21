import 'budget.dart';

class DayPlan {
  final Budget budget;
  final bool memorize;
  const DayPlan(this.budget, {this.memorize = false});
  List<int> get minutes =>
      budget == Budget.normal ? const [20, 15, 15, 10] : const [5, 4, 3, 3];
  int get memorizationMinutes => memorize ? minutes[1] ~/ 3 : 0;
}

class Activity {
  final String id, family;
  final int seconds;
  final double value;
  final bool licensed, mediaReady;
  final Set<String> requires;
  final DateTime? due;
  const Activity(
    this.id,
    this.family,
    this.seconds,
    this.value, {
    this.licensed = false,
    this.mediaReady = true,
    this.requires = const {},
    this.due,
  });
  int get minutes => (seconds / 60).ceil();
  static double priority(
    double growth,
    double risk,
    double goal,
    double diagnosis,
    double fatigue,
  ) => .35 * growth + .25 * risk + .25 * goal + .15 * diagnosis - .2 * fatigue;
}

class _Selection {
  final double total;
  final List<Activity> items;
  const _Selection(this.total, this.items);
  bool beats(_Selection other) {
    if ((total - other.total).abs() > 1e-10) return total > other.total;
    for (var i = 0; i < items.length && i < other.items.length; i++) {
      final c = Planner.compare(items[i], other.items[i]);
      if (c != 0) return c < 0;
    }
    return items.length < other.items.length;
  }
}

abstract final class Planner {
  static int compare(Activity a, Activity b) {
    final order = (a.due?.millisecondsSinceEpoch ?? 8640000000000000).compareTo(
      b.due?.millisecondsSinceEpoch ?? 8640000000000000,
    );
    return order == 0 ? a.id.compareTo(b.id) : order;
  }

  /// One candidate per family. A candidate can be a preordered teaching block.
  static List<Activity> plan(
    Iterable<Activity> pool,
    int minutes, {
    Set<String> learned = const {},
  }) {
    if (minutes < 0 || minutes > 1440) throw RangeError.range(minutes, 0, 1440);
    final groups = <String, List<Activity>>{};
    final ids = <String>{};
    for (final a in pool) {
      if (!a.licensed ||
          !a.mediaReady ||
          !learned.containsAll(a.requires) ||
          a.seconds <= 0 ||
          !a.value.isFinite ||
          a.value <= 0 ||
          !ids.add(a.id)) {
        continue;
      }
      groups.putIfAbsent(a.family, () => []).add(a);
    }
    final dp = List.filled(minutes + 1, const _Selection(0, []));
    for (final group in groups.values) {
      for (int t = minutes; t > 0; t--) {
        for (final a in group) {
          if (a.minutes > t) continue;
          final prev = dp[t - a.minutes];
          final candidate = _Selection(
            prev.total + a.value,
            [...prev.items, a]..sort(compare),
          );
          if (candidate.beats(dp[t])) dp[t] = candidate;
        }
      }
    }
    return List.unmodifiable(dp.last.items);
  }
}
