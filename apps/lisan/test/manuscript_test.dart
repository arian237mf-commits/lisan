import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_store/local_store.dart';
import 'package:learning_core/learning_core.dart';
import 'package:lisan/features/manuscript.dart';

// Generated solely for the test from the local synthetic PDF title.
const png =
    'iVBORw0KGgoAAAANSUhEUgAAAFAAAAAaCAIAAACvsEzwAAAACXBIWXMAAAHFAAABxQG6eNsrAAACj0lEQVRYw+2XPWgiQRTH36pJtJZUEra1io0kiLZBFNKlCqksFJLGZi2tghYWCorRRhTBJiZI0gRsFCUsIcEVVyRFgoof4IofICbR3fWKgb0lBO4ul4ODzKvem/2/nfebN8PsEqvVCr6TKeCbGQbGwBgYA2NgDPwfA4uiOBgMkP/6+sowDMuyDMNMJhNJ8/Lygpx+vw8AHMfJv15Yln18fJTCTqfDcZwUTqfT5+dnKURv6Ha78hp6vR5yBEFoNBqiKALAeDxuNptfDzyfzzOZjBReXFwkEonxeFwoFNBIs9kMh8PI93g8lUollUoRBCGlJJPJXq8XCAQAgKbpq6uraDTabrcBYDab+f1+mqZzuRwSx+Px8/NzOUmr1To5OeF5HgBSqVS/3w+FQgDw8PCQTqfli/X1W1qtVpMkabVai8WiyWRCgzc3NyqVCvkGg+Hy8vJd1mAwoGmaJEkAKBaLx8fHLpcrn88j/oODg8PDQ5ZlkbhUKnEcZzabpXSSJKXQ4XDs7u6iDuv1+tFotLm5+c/PsMFgoCjK5/MJggAA1WqV47j7+3v0dH9///r6Wq7f3t6mKKperwMAQRCiKC4WC7RGKpUKtU46Akaj8enp6e3t7cOpRVEMBoNOpxMAdDrd3t5erVb7euDb29tYLFatVofDYblc9nq96XR6Y2NDqVTe3d0dHR35fD5ph+/s7GxtbcnTGYY5OztDrbDb7aenp5FIxGazAYDJZMpms4FAwGKxILFGo3G73X6//8PiKIoSBKFUKgFANBotl8tarfYvgYnf+VtaLpdra2ufm4DneYVCoVD8XNnFYrG+vv6uk3LBh7ZarXie/3QZfwaM72EMjIExMAbGwBgYA2NgDPxr+wEdMzlb1zi6NgAAAABJRU5ErkJggg==';
LocalBook source(String id) => LocalBook.fromJson({
  'version': 1,
  'edition': id * 64,
  'pages': [
    {'raw': '', 'image': png},
  ],
});
void main() {
  final a = source('a'), b = source('b');
  final refs = {
    for (final book in [a, b]) book.edition: book,
  };
  test(
    'MAN01 exact point, independent layers, two images and renewed permission',
    () {
      final d = Collation();
      expect(() => d.point(a, 1, 0, 0), throwsStateError);
      expect(() => d.permit(a, ''), throwsFormatException);
      for (final book in refs.values) {
        d.permit(book, 'test fixture');
      }
      final first = d.point(a, 1, 7, 9), second = d.point(b, 1, 21, 6);
      for (final type in ReadingLayer.values) {
        d.record(
          first,
          type,
          type.name,
          other: type == ReadingLayer.variant ? second : null,
        );
      }
      expect(() => d.point(a, 1, 80, 0), throwsFormatException);
      expect(
        () => d.record(first, ReadingLayer.variant, 'v'),
        throwsFormatException,
      );
      final save = jsonEncode(d.export());
      expect(save, isNot(contains(png)));
      final restored = Collation();
      expect(() => restored.import(jsonDecode(save), refs), throwsStateError);
      for (final book in refs.values) {
        restored.permit(book, 'test fixture');
      }
      restored.import(jsonDecode(save), refs);
      expect(restored.rows.map((r) => r.text), [
        'transcription',
        'conjecture',
        'correction',
        'variant',
      ]);
      final row = restored.rows.last;
      expect(row.other!.book.edition, b.edition);
      expect((row.at.page, row.at.x, row.at.y), (1, 7, 9));
      final altered = jsonDecode(save);
      altered.last['other']['digest'] = '0' * 64;
      expect(() => restored.import(altered, refs), throwsFormatException);
      expect(restored.rows.length, 4);
      restored.revoke(b);
      expect(() => restored.export(), throwsStateError);
    },
  );
  testWidgets('page tap and exact return to the manuscript point', (t) async {
    final d = Collation()..permit(a, 'test fixture');
    final at = d.point(a, 1, 7, 9);
    d.record(at, ReadingLayer.conjecture, '?');
    await t.pumpWidget(MaterialApp(home: ManuscriptView(a, d)));
    await t.pumpAndSettle();
    final image = find.byKey(const Key('folio'));
    await t.tapAt(t.getCenter(image));
    await t.pumpAndSettle();
    expect(find.textContaining('x=40'), findsWidgets);
    final row = find.text('?');
    await t.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(row);
    await t.pumpAndSettle();
    expect(find.textContaining('x=7 · y=9'), findsWidgets);
  });
}
