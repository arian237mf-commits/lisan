import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:local_store/local_store.dart';
import 'package:test/test.dart';

void main() {
  // Invented Latin fixture only, no religious text or real edition.
  final rows = {'1:1': 'a\u0301\u0327b cd', '1:2': 'ef'};
  final raw = utf8.encode(jsonEncode(rows));
  EditionPin pin(List<int> bytes) => EditionPin(
    id: 'fixture',
    revision: 'test-only',
    script: 'mock',
    numbering: 'test',
    basmala: 'not-applicable',
    checksum: sha256.convert(bytes).toString(),
    counts: [2],
    approval: 'fixture only',
  );
  test(
    'changed byte, reordered reference, bad count and wrong edition refused',
    () {
      expect(
        () => Edition.open(pin(raw), [...raw]..[8] ^= 1),
        throwsFormatException,
      );
      final wrong = utf8.encode(jsonEncode({'1:1': 'a', '1:3': 'c'}));
      expect(() => Edition.open(pin(wrong), wrong), throwsFormatException);
      final e = Edition.open(pin(raw), raw);
      expect(() => e.original('2:1'), throwsRangeError);
      expect(e.original('1:1'), rows['1:1']);
    },
  );
  test(
    'multiple marks, reversible search index, reviewed many-to-many spans, isolated mismatch',
    () {
      final e = Edition.open(pin(raw), raw);
      final line = e.index('1:1');
      expect(line.key, 'ab cd');
      expect(line.rawRange(0, 2), (0, 4));
      expect(line.keyRange(1, 4), (0, 2));
      expect(
        e.align('1:1', [(0, 4), (5, 7)], ['x', 'y', 'z'], reviewed: true),
        isNotNull,
      );
      expect(e.align('1:1', [(0, 1)], ['x'], reviewed: true), isNull);
      expect(e.align('1:2', [(0, 2)], ['x'], reviewed: false), isNull);
      expect(e.original('1:1'), rows['1:1']);
    },
  );
}
