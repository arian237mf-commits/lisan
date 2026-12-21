import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';

void main() {
  final id = 'a' * 64;
  final book = LocalBook.fromJson({
    'version': 1,
    'edition': id,
    'pages': [
      for (var n = 0; n < 10; n++)
        {'raw': '😀 #$n *', 'image': '', 'boxes': []},
    ],
  });
  Map<String, dynamic> cite(int n) => {
    'edition': id,
    'page': n + 1,
    'start': 2,
    'quote': '#$n',
  };
  Map<String, dynamic> claim(String type, int n) => {
    'type': type,
    'from': 'w0',
    'to': 'w1',
    'ref': cite(n),
    'confidence': 'low',
    'contact': '?',
    'sound': '?',
    'counter': cite(8),
    'objection': '?',
    'pairs': ['w0', 'w1'],
  };
  Map<String, dynamic> dossier() => {
    'version': 1,
    'sense': 'test-only',
    'witnesses': [
      for (final (n, lang) in ['ar', 'fa', 'he', 'arc', 'syr'].indexed)
        {
          'id': 'w$n',
          'language': lang,
          'form': '#$n',
          'transcription': 'T$n',
          'context': '*',
          'ref': cite(n),
          'basis': 'test',
          'confidence': 'unknown',
          if (n != 1) 'years': [4 - n, 6 - n],
        },
    ],
    'claims': [claim('loan', 5), claim('cognate', 6), claim('coincidence', 7)],
  };
  Timeline read(Map<String, dynamic> data) =>
      Timeline.fromJson(data, {id: book});
  test(
    'HIS01 alternatives retain distinct retrievable citations and objections',
    () {
      final t = read(dossier());
      expect(t.claims.map((c) => c.type), [
        Origin.loan,
        Origin.cognate,
        Origin.coincidence,
      ]);
      expect(t.claims.map((c) => c.ref.page), [6, 7, 8]);
      expect(t.claims.first.counter.quote, '#8');
      expect(t.claims.first.confidence, Confidence.low);
      expect(t.claims[1].unresolved, isTrue);
      expect(
        Origin.values,
        containsAll([
          Origin.derivation,
          Origin.calque,
          Origin.semanticShift,
          Origin.origin,
        ]),
      );
    },
  );
  test(
    'HIS02 five distinct languages, stable ranges and unknown date apart',
    () {
      final t = read(dossier());
      expect(t.events.map((w) => w.language), [
        Tongue.syr,
        Tongue.arc,
        Tongue.he,
        Tongue.ar,
        Tongue.fa,
      ]);
      expect(t.events.first.years, (0, 2));
      expect(t.events.last.years, isNull);
      expect(t.events.last.ref.pageText, '😀 #1 *');
      expect(t.events.last.ref.end, 4);
    },
  );
  test(
    'no invented or mismatched reference, invalid direction or inverted dates',
    () {
      for (final change in [
        (Map d) => d['claims'][0]['from'] = 'missing',
        (Map d) => d['claims'][0]['ref'] = cite(0)..['quote'] = 'wrong',
        (Map d) => d['witnesses'][1]['years'] = [10, 9],
        (Map d) => d['witnesses'][2]['form'] = 'missing',
        (Map d) => d['witnesses'][3]['ref']['start'] = 1,
        (Map d) => d['claims'][0]['counter'] = cite(12),
        (Map d) => d['claims'][0]['confidence'] = 'certain',
      ]) {
        final data = dossier();
        change(data);
        expect(() => read(data), throwsFormatException);
      }
    },
  );
}
