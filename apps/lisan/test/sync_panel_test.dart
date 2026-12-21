import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_store/local_store.dart';
import 'package:lisan/features/sync_panel.dart';

void main() {
  testWidgets('no consent by default and preparing a note works offline', (
    t,
  ) async {
    final log = await openLog(':memory:');
    addTearDown(log.close);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [SyncPanel(log, 'https://example.invalid/v1/sync')],
          ),
        ),
      ),
    );
    await t.tap(find.text('همگام‌سازی انتخابی'));
    await t.pumpAndSettle();
    expect(find.text('ارسال صف و دریافت'), findsNothing);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    for (final (i, s) in ['owner', 'phone', '', 'test', 'draft'].indexed) {
      await t.enterText(find.byType(TextField).at(i), s);
    }
    final enqueue = find.text('افزودن به صف محلی');
    await t.ensureVisible(enqueue);
    await t.tap(enqueue);
    await t.pumpAndSettle();
    expect(await log.readSync(), contains('draft'));
    expect((await log.snapshot()).notes, isEmpty);
  });
}
