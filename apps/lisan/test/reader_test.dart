import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/features/reader.dart';

void main() {
  testWidgets(
    'reading modes, selectable pointing, adjacent page and bookmark',
    (t) async {
      final book = LocalBook.fromJson({
        'version': 1,
        'edition': 'a' * 64,
        'pages': [
          {'raw': 'ب', 'image': ''},
          {'raw': 'next', 'image': ''},
        ],
      });
      final d = ReadingDesk()
        ..add(
          ReadingMark(MarkKind.pointing, PageCitation(book, 1, 0, 'ب'), 'بَ'),
        );
      await t.pumpWidget(MaterialApp(home: ReaderView(book, d)));
      await t.pumpAndSettle();
      expect(find.text('بَ'), findsOneWidget);
      await t.tap(find.text('نمایش حرکت پیشنهادی'));
      await t.pumpAndSettle();
      expect(find.text('بَ'), findsNothing);
      expect(book.page(1).raw, 'ب');
      for (final mode in ['نیمه‌مستقل', 'پژوهشی']) {
        await t.tap(find.text(mode));
        await t.pumpAndSettle();
      }
      expect(find.textContaining('اعتبار روایت'), findsOneWidget);
      await t.tap(find.byTooltip('صفحهٔ بعد'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('نشانک صفحه'));
      await t.pumpAndSettle();
      expect(d.marks.last.ref.quote, 'next');
      expect(d.marks.last.ref.page, 2);
    },
  );
}
