import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/features/history.dart';

void main() {
  testWidgets('unknown date stays explicit and tapping opens the exact page', (
    t,
  ) async {
    final id = 'a' * 64;
    final book = LocalBook.fromJson({
      'version': 1,
      'edition': id,
      'pages': [
        {'raw': 'X test X', 'image': ''},
      ],
    });
    final timeline = Timeline.fromJson(
      {
        'version': 1,
        'sense': 'draft',
        'witnesses': [
          {
            'id': 'a',
            'language': 'arc',
            'form': 'test',
            'transcription': 't',
            'context': 'X',
            'ref': {'edition': id, 'page': 1, 'start': 2, 'quote': 'test'},
            'basis': '?',
            'confidence': 'unknown',
          },
        ],
        'claims': [],
      },
      {id: book},
    );
    await t.pumpWidget(MaterialApp(home: HistoryView(timeline)));
    expect(find.textContaining('پیدایش'), findsOneWidget);
    expect(find.textContaining('تاریخ نامعلوم'), findsOneWidget);
    await t.tap(find.textContaining('آرامی'));
    await t.pumpAndSettle();
    expect(find.text('X test X', findRichText: true), findsWidgets);
    expect(find.textContaining('۲ تا ۶'), findsOneWidget);
  });
}
