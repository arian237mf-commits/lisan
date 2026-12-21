import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/main.dart';
import 'package:local_store/local_store.dart';
import 'lesson_flow_test.dart' show tapLabel;

void main() {
  testWidgets(
    'real SQLite offline two-day session, review and assisted response',
    (t) async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      var now = DateTime.utc(2026, 2, 1, 12);
      final path = '${dir.path}/days.db';
      Future<AttemptLog> launch() async {
        final store = await openLog(path);
        await t.pumpWidget(
          Lisan(store: store, budget: MemoryBudget(), now: () => now),
        );
        await t.pumpAndSettle();
        return store;
      }

      var store = await launch();
      await tapLabel(t, 'جلسهٔ کوتاه');
      expect(find.textContaining('۵ گفتار'), findsOneWidget);
      await tapLabel(t, 'شروع درس');
      await tapLabel(t, 'بِ');
      await t.pumpWidget(const SizedBox());
      await store.close();
      store = await launch();
      expect(find.textContaining('حرف را درست'), findsOneWidget);
      expect(find.text('مرور سررسید'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await store.close();
      now = now.add(const Duration(days: 1));
      store = await launch();
      addTearDown(store.close);
      await tapLabel(t, 'مرور سررسید');
      expect(find.textContaining('حرف را درست'), findsNothing);
      await tapLabel(t, 'راهنما');
      await tapLabel(t, 'بَ');
      final mastery = Mastery.replay(
        await store.history(),
        await store.plans(),
      );
      expect(mastery.values.single.score, (1, 3));
      expect((await store.plans()).length, 2);
    },
  );
}
