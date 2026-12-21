import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lisan/features/lexicon.dart';

void main() {
  testWidgets('draft navigation: going roots, families and ambiguous sense', (
    t,
  ) async {
    final g = demoGraph();
    expect(
      g.search('رفتن').map((e) => e.root).whereType<String>().toSet(),
      hasLength(2),
    );
    expect(g.search('دفتر').length, 2);
    expect(g.search('نوشت‌افزار').single.label, 'دفتر');
    expect(g.search('محل کار').single.label, 'دفتر');
    expect(g.search('علم').length, 4);
    expect(g.search('نوشتن').length, 4);
    await t.pumpWidget(const MaterialApp(home: LexiconView()));
    for (final text in ['علم', 'نوشتن', 'رفتن']) {
      await t.enterText(find.byType(TextField), text);
      await t.pump();
      expect(find.byType(ListTile), findsWidgets);
    }
    await t.tap(find.text('ذَهَبَ'));
    await t.pumpAndSettle();
    expect(find.textContaining('هم‌معنا'), findsWidgets);
    expect(find.textContaining('راح'), findsWidgets);
  });
}
