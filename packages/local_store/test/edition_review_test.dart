import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:local_store/local_store.dart';
import 'package:test/test.dart';

void main() {
  final raw = utf8.encode(jsonEncode({'1:1': 'a b', '1:2': 'c'}));
  final map = utf8.encode(
    jsonEncode({
      '1:1': [
        {
          'spans': [
            [0, 1],
            [2, 3],
          ],
          'ids': ['x', 'y', 'z'],
        },
      ],
      '1:2': [
        {
          'spans': [
            [0, 1],
          ],
          'ids': ['v'],
        },
      ],
    }),
  );
  Map<String, dynamic> pin() => {
    'id': 'fixture',
    'revision': 'test',
    'reading': 'test',
    'script': 'Latin',
    'numbering': 'fixture',
    'basmala': 'not applicable',
    'counts': [2],
    'checksum': sha256.convert(raw).toString(),
    'approval': 'unit-test only',
    'mappingChecksum': sha256.convert(map).toString(),
    'mappingApproval': 'unit-test only',
    'rights': {'store': 'allow', 'display': 'allow', 'extract': 'allow'},
    'permission': 'synthetic fixture',
  };
  test('only a separate pin with declared uses admits a full edition', () {
    for (final field in [
      'approval',
      'permission',
      'reading',
      'script',
      'basmala',
      'checksum',
      'rights',
    ]) {
      expect(
        () => EditionReview.check(pin()..remove(field), raw, map),
        throwsFormatException,
      );
    }
    final p = pin();
    p['rights']['display'] = 'unknown';
    expect(() => EditionReview.check(p, raw, map), throwsFormatException);
    expect(
      () => EditionReview.check(pin(), [...raw]..last = 42, map),
      throwsFormatException,
    );
    final r = EditionReview.check(pin(), raw, map);
    expect(r.edition.original('1:1'), 'a b');
    expect(r.hidden, isEmpty);
    expect(r.links['1:1']!.single.analyses, ['x', 'y', 'z']);
  });
  test(
    'missing, stale, partial, repeated or reordered links fail closed without changing source',
    () {
      for (final bad in [
        [
          {
            'spans': [
              [0, 1],
            ],
            'ids': ['x'],
          },
        ],
        [
          {
            'spans': [
              [2, 3],
              [0, 1],
            ],
            'ids': ['x'],
          },
        ],
        [
          {
            'spans': [
              [0, 1],
              [2, 3],
            ],
            'ids': ['x', 'x'],
          },
        ],
        [
          {
            'spans': [
              [0, 1],
              [2, 3],
              [2, 3],
            ],
            'ids': ['x'],
          },
        ],
        [
          {
            'spans': [
              [0, 2],
              [2, 3],
            ],
            'ids': ['x'],
          },
        ],
        null,
      ]) {
        final changed = jsonDecode(utf8.decode(map));
        changed['1:1'] = bad;
        final data = utf8.encode(jsonEncode(changed));
        final p = pin()..['mappingChecksum'] = sha256.convert(data).toString();
        final r = EditionReview.check(p, raw, data);
        expect(r.hidden, ['1:1']);
        expect(r.links.keys, ['1:2']);
        expect(r.edition.original('1:1'), 'a b');
      }
      for (final row in [
        pin()..remove('mappingApproval'),
        pin()..['mappingChecksum'] = '0' * 64,
      ]) {
        final result = EditionReview.check(row, raw, map);
        expect(result.hidden.length, 2);
        expect(result.edition.original('1:2'), 'c');
      }
    },
  );
}
