import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/main.dart';
import 'package:local_store/local_store.dart';

Future<void> tapLabel(WidgetTester t, String label) async {
  final button = find.text(label);
  await t.ensureVisible(button);
  await t.pumpAndSettle();
  await t.tap(button);
  await t.pumpAndSettle();
}

Future<void> launch(WidgetTester t, AttemptLog store) async {
  await t.pumpWidget(Lisan(budget: MemoryBudget(), store: store));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('offline supported lesson persists hint and feedback on disk', (
    t,
  ) async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/test.db';
    var store = await openLog(path);
    await launch(t, store);
    expect(find.textContaining('مبتدی'), findsWidgets);
    expect(find.text('انتقال و بازیابی'), findsOneWidget);
    await tapLabel(t, 'شروع درس');
    expect(find.textContaining('نقطهٔ ب'), findsOneWidget);
    await tapLabel(t, 'راهنما');
    await t.pumpWidget(const SizedBox());
    await store.close();
    store = await openLog(path);
    addTearDown(store.close);
    await launch(t, store);
    expect(find.textContaining('اول نقطه'), findsOneWidget);
    await tapLabel(t, 'بِ');
    expect(find.textContaining('حرف را درست'), findsOneWidget);
    await tapLabel(t, 'بَ');
    expect(find.textContaining('نقطه پایین'), findsOneWidget);
    final attempts = (await store.history()).where(
      (e) => e.kind == ActionKind.attempt,
    );
    expect(attempts.map((e) => e.result), [Outcome.fail, Outcome.pass]);
    expect(attempts.every((e) => e.help), isTrue);
    await tapLabel(t, 'تعویض تمرین');
    expect(find.textContaining('جای نقطه'), findsWidgets);
    await tapLabel(t, 'مکث');
    await tapLabel(t, 'ادامه');
    expect(find.textContaining('جای نقطه'), findsWidgets);
  });
  testWidgets('optional self-check stops; no recording and unknown distinct', (
    t,
  ) async {
    final store = MemoryLog();
    await launch(t, store);
    await tapLabel(t, 'سنجش اختیاری');
    await tapLabel(t, 'نمی‌دانم');
    await tapLabel(t, 'نمی‌توانم ضبط کنم');
    await tapLabel(t, 'پایان سنجش');
    await tapLabel(t, 'شروع درس');
    final actions = await store.history();
    expect(actions.any((e) => e.data.contains('unknown')), isTrue);
    expect(actions.any((e) => e.data.contains('noMic')), isTrue);
    expect(actions.where((e) => e.result != null), isEmpty);
  });
}
