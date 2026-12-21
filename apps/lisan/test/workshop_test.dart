import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lisan/features/workshop.dart';

void main() {
  testWidgets(
    'development workshop shows source, subject switch and passive rationale',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: WorkshopView()));
      expect(
        find.textContaining('كَتَبَ الطَّالِبُ الدَّرْسَ'),
        findsOneWidget,
      );
      await tester.tap(find.text('تغییر فاعل'));
      await tester.pumpAndSettle();
      expect(find.textContaining('الطَّالِبَةُ'), findsWidgets);
      await tester.tap(find.text('مجهول'));
      await tester.pumpAndSettle();
      expect(find.textContaining('نایب فاعل'), findsWidgets);
      expect(find.textContaining('پیش‌نویس'), findsOneWidget);
    },
  );
}
