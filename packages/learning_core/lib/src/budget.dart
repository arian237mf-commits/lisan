enum Budget {
  normal(60),
  short(15);

  const Budget(this.minutes);
  final int minutes;
}

abstract interface class TimeBudget {
  Budget get current;
  void select(Budget value);
}

final class MemoryBudget implements TimeBudget {
  @override
  Budget current = Budget.normal;
  @override
  void select(Budget value) => current = value;
}
