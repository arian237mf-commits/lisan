import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';
import 'dart:convert';

void main() {
  LocalBook book(String k, String text) => LocalBook.fromJson({
    'version': 1,
    'edition': k * 64,
    'pages': [
      {'raw': '😀 $text end', 'image': ''},
    ],
  });
  final a = book('a', 'ب'), b = book('b', 'B'), c = book('c', 'C');
  final sources = {
    for (final x in [a, b, c]) x.edition: x,
  };
  final first = PageCitation(a, 1, 2, 'ب'),
      second = PageCitation(b, 1, 2, 'B'),
      third = PageCitation(c, 1, 2, 'C');
  test(
    'LIB02 separate marks, persistent exact notes and an optional vowel layer',
    () {
      final desk = ReadingDesk();
      for (final kind in [
        MarkKind.note,
        MarkKind.bookmark,
        MarkKind.highlight,
        MarkKind.dictionary,
      ]) {
        desk.add(ReadingMark(kind, first, 'local'));
      }
      desk.add(ReadingMark(MarkKind.pointing, first, 'بَ'));
      expect(
        () => ReadingMark(MarkKind.pointing, first, 'تَ'),
        throwsFormatException,
      );
      final raw = jsonEncode(desk.toJson());
      final restored = ReadingDesk.read(jsonDecode(raw), sources);
      expect(restored.forPage(a, 1), hasLength(5));
      expect(restored.forPage(b, 1), isEmpty);
      expect(restored.marks.last.ref.quote, 'ب');
      expect(restored.marks.last.ref.pageText, '😀 ب end');
      restored.remove(restored.marks.last);
      expect(restored.marks.length, 4);
      expect(
        () => ReadingDesk.read(jsonDecode(raw.replaceAll('😀', 'X')), sources),
        throwsFormatException,
      );
    },
  );
  test(
    'LIB03 exact two-edition variant, separately attributed commentary, chronology and chain',
    () {
      final desk = ReadingDesk();
      desk.add(ReadingMark(MarkKind.variant, first, 'delta', other: second));
      desk.add(ReadingMark(MarkKind.commentary, third, 'reader', other: first));
      for (final k in [
        MarkKind.attribution,
        MarkKind.written,
        MarkKind.copyDate,
        MarkKind.eventDate,
        MarkKind.chain,
        MarkKind.body,
      ]) {
        desk.add(ReadingMark(k, first, k.name));
      }
      expect(
        () => ReadingMark(MarkKind.variant, first, 'wrong', other: first),
        throwsFormatException,
      );
      expect(
        () => ReadingMark(MarkKind.commentary, third, 'missing'),
        throwsFormatException,
      );
      final d = ReadingDesk.read(
        jsonDecode(jsonEncode(desk.toJson())),
        sources,
      );
      expect(d.forPage(a, 1).length, 8);
      expect(d.forPage(b, 1).single.other!.quote, 'B');
      expect(d.forPage(c, 1).single.ref.quote, 'C');
      expect(
        () => ReadingDesk.read(d.toJson(), {a.edition: a, b.edition: b}),
        throwsFormatException,
      );
    },
  );
}
