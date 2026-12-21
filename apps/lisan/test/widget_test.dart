import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader("NotoArabic")
          ..addFont(rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf")))
        .load();
  });
  for (final width in [320.0, 768.0, 1440.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('RTL $width $brightness at 200% with keyboard and Arabic', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 780);
        final platform = tester.platformDispatcher;
        platform.textScaleFactorTestValue = 2;
        platform.platformBrightnessTestValue = brightness;
        addTearDown(() {
          tester.view.reset();
          platform.clearAllTestValues();
        });
        final budget = MemoryBudget();
        await tester.pumpWidget(Lisan(budget: budget, store: MemoryLog()));
        await tester.pumpAndSettle();
        final heading = find.text('امروز');
        final context = tester.element(heading);
        expect(Directionality.of(context), TextDirection.rtl);
        expect(Theme.of(context).brightness, brightness);
        expect(MediaQuery.textScalerOf(context).scale(16), 32);
        await tester.scrollUntilVisible(
          find.byType(SelectableText),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('بَ'), findsOneWidget);
        expect(find.textContaining('\u2066L0.1 (1/6)\u2069'), findsOneWidget);
        final switcher = find.text('جلسهٔ کوتاه');
        await tester.ensureVisible(switcher);
        expect(
          tester
              .getSize(find.widgetWithText(FilledButton, 'جلسهٔ کوتاه'))
              .height,
          greaterThanOrEqualTo(48),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(budget.current, Budget.short);
        expect(find.text('۱۵ دقیقه'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
