import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/features/contrasts.dart';

void main() {
  testWidgets('two versions, reveal commentary and open its precise source', (
    t,
  ) async {
    final id = 'f' * 64;
    final book = LocalBook.fromJson({
      'version': 1,
      'edition': id,
      'pages': [
        {'raw': 'A B E', 'image': ''},
      ],
    });
    Map ref(int start) => {
      'edition': id,
      'page': 1,
      'start': start,
      'quote': book.page(1).raw[start],
    };
    final lab = WorkshopSources.read(
      {
        'version': 1,
        'paradigms': [],
        'contrasts': [
          {
            'type': 'brevity',
            'before': ref(0),
            'after': ref(2),
            'explanation': ref(4),
          },
        ],
      },
      {id: book},
    );
    await t.pumpWidget(MaterialApp(home: ContrastView(lab)));
    expect(find.textContaining('بازبینی‌نشده'), findsWidgets);
    expect(find.text('E'), findsNothing);
    await t.tap(find.text('ایجاز'));
    await t.pumpAndSettle();
    expect(find.text('A'), findsWidgets);
    expect(find.text('B'), findsWidgets);
    await t.tap(find.text('دیدن توضیح'));
    await t.pumpAndSettle();
    expect(find.text('E'), findsOneWidget);
    await t.tap(find.text('E'));
    await t.pumpAndSettle();
    expect(find.textContaining('۴ تا ۵'), findsOneWidget);
  });
}
