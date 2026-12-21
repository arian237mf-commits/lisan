import 'dart:convert';
import 'package:characters/characters.dart';
import 'package:crypto/crypto.dart';

/// Provisioned by the reviewer, outside the imported data.
class EditionPin {
  final String id,
      revision,
      reading,
      script,
      numbering,
      basmala,
      checksum,
      approval;
  final List<int> counts;
  EditionPin({
    required this.id,
    required this.revision,
    this.reading = 'hafs-an-asim',
    required this.script,
    required this.numbering,
    required this.basmala,
    required this.checksum,
    required List<int> counts,
    required this.approval,
  }) : counts = List.unmodifiable(counts) {
    if ([
          id,
          revision,
          reading,
          script,
          numbering,
          basmala,
          approval,
        ].any((s) => s.trim().isEmpty) ||
        counts.isEmpty ||
        counts.any((n) => n <= 0)) {
      throw const FormatException('missing edition metadata');
    }
  }
}

typedef Span = (int, int);
typedef WordAlignment = ({
  String reference,
  List<Span> spans,
  List<String> analyses,
});

class Edition {
  final EditionPin pin;
  final Map<String, String> _lines;
  Edition._(this.pin, this._lines);
  factory Edition.open(EditionPin pin, List<int> bytes) {
    if (sha256.convert(bytes).toString() != pin.checksum) {
      throw const FormatException('edition mismatch');
    }
    final data = jsonDecode(utf8.decode(bytes));
    final rows = <String, String>{};
    if (data is! Map) throw const FormatException('invalid reference file');
    for (final (i, count) in pin.counts.indexed) {
      for (var j = 1; j <= count; j++) {
        final ref = '${i + 1}:$j';
        final value = data[ref];
        if (value is! String || value.trim().isEmpty) {
          throw const FormatException('missing reference');
        }
        rows[ref] = value;
      }
    }
    if (rows.length != data.length || jsonEncode(rows) != utf8.decode(bytes)) {
      throw const FormatException('reference order or duplicate');
    }
    return Edition._(pin, Map.unmodifiable(rows));
  }
  String original(String ref) =>
      _lines[ref] ?? (throw RangeError('unknown reference'));
  SearchLine index(String ref) => SearchLine(original(ref));
  WordAlignment? align(
    String ref,
    List<Span> spans,
    List<String> ids, {
    required bool reviewed,
  }) {
    if (!reviewed ||
        !_lines.containsKey(ref) ||
        ids.isEmpty ||
        spans.isEmpty ||
        ids.any((s) => s.trim().isEmpty)) {
      return null;
    }
    final text = original(ref);
    final words = RegExp(
      r'\S+',
    ).allMatches(text).map((m) => (m.start, m.end)).toSet();
    if (spans.toSet().length != spans.length || !words.containsAll(spans)) {
      return null;
    }
    return (
      reference: ref,
      spans: List<Span>.unmodifiable(spans),
      analyses: List<String>.unmodifiable(ids),
    );
  }
}

/// UTF-16 offsets are always expanded to whole grapheme boundaries.
class SearchLine {
  final _ranges = <({Span raw, Span simple})>[];
  late final String key;
  SearchLine(String source) {
    final b = StringBuffer();
    var offset = 0;
    for (final cluster in source.characters) {
      final start = b.length;
      b.write(cluster.replaceAll(RegExp(r'\p{M}', unicode: true), ''));
      _ranges.add((
        raw: (offset, offset + cluster.length),
        simple: (start, b.length),
      ));
      offset += cluster.length;
    }
    key = b.toString();
  }
  Span rawRange(int start, int end) => _map(start, end, false);
  Span keyRange(int start, int end) => _map(start, end, true);
  Span _map(int start, int end, bool forward) {
    if (start < 0 ||
        start >= end ||
        _ranges.isEmpty ||
        end > (forward ? _ranges.last.raw.$2 : key.length)) {
      throw RangeError('span');
    }
    final matches = <Span>[];
    for (final range in _ranges) {
      final source = forward ? range.raw : range.simple;
      if (source.$1 < end && source.$2 > start) {
        matches.add(forward ? range.simple : range.raw);
      }
    }
    if (matches.isEmpty) throw RangeError('empty mapping');
    return (matches.first.$1, matches.last.$2);
  }
}

/// Preflight only. The trusted pin comes from a reviewer, never from the book.
/// Missing or corrupt secondary data cannot rewrite or suppress the original.
class EditionReview {
  final Edition edition;
  final Map<String, List<WordAlignment>> links;
  final List<String> hidden;
  EditionReview._(this.edition, this.links, this.hidden);

  factory EditionReview.check(Map pin, List<int> source, List<int>? mapping) {
    String field(String name) {
      final v = pin[name];
      if (v is! String || v.trim().isEmpty) {
        throw const FormatException('incomplete source identity');
      }
      return v;
    }

    field('permission');
    final rights = pin['rights'];
    final counts = pin['counts'];
    if (rights is! Map ||
        rights['store'] != 'allow' ||
        rights['display'] != 'allow' ||
        counts is! List ||
        counts.any((n) => n is! int) ||
        source.length > 32 * 1024 * 1024) {
      throw const FormatException('source permissions, size or counts');
    }
    final edition = Edition.open(
      EditionPin(
        id: field('id'),
        revision: field('revision'),
        reading: field('reading'),
        script: field('script'),
        numbering: field('numbering'),
        basmala: field('basmala'),
        checksum: field('checksum'),
        approval: field('approval'),
        counts: counts.cast<int>(),
      ),
      source,
    );
    final rows = <String, List<WordAlignment>>{};
    final refs = edition._lines.keys;
    final approval = pin['mappingApproval'];
    if (mapping != null &&
        mapping.length <= 32 * 1024 * 1024 &&
        rights['extract'] == 'allow' &&
        approval is String &&
        approval.trim().isNotEmpty &&
        pin['mappingChecksum'] == sha256.convert(mapping).toString()) {
      try {
        final raw = utf8.decode(mapping);
        final table = jsonDecode(raw);
        if (table is Map &&
            jsonEncode(table) == raw &&
            table.keys.every(edition._lines.containsKey)) {
          for (final ref in refs) {
            final links = _complete(edition, ref, table[ref]);
            if (links != null) rows[ref] = links;
          }
        }
      } on FormatException {
        // Malformed UTF-8 or JSON disables this mapping, not the edition.
        rows.clear();
      }
    }
    return EditionReview._(
      edition,
      Map.unmodifiable(rows),
      List.unmodifiable(refs.where((ref) => !rows.containsKey(ref))),
    );
  }

  static List<WordAlignment>? _complete(Edition e, String ref, Object? groups) {
    if (groups is! List || groups.isEmpty) return null;
    final expected = RegExp(
      r'\S+',
    ).allMatches(e.original(ref)).map((m) => (m.start, m.end)).toList();
    var cursor = 0;
    final result = <WordAlignment>[];
    final seen = <String>{};
    for (final g in groups) {
      if (g is! Map || g['spans'] is! List || g['ids'] is! List) return null;
      final spans = <Span>[], ids = <String>[];
      for (final pair in g['spans']) {
        if (pair case [int a, int b]) {
          if (cursor >= expected.length || expected[cursor++] != (a, b)) {
            return null;
          }
          spans.add((a, b));
        } else {
          return null;
        }
      }
      for (final id in g['ids']) {
        if (id is! String || !seen.add(id)) return null;
        ids.add(id);
      }
      final group = e.align(ref, spans, ids, reviewed: true);
      if (group == null) return null;
      result.add(group);
    }
    return cursor == expected.length ? List.unmodifiable(result) : null;
  }
}
