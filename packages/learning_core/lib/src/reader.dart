import 'history.dart';

enum MarkKind {
  bookmark('نشانک'),
  note('یادداشت شخصی'),
  highlight('برجسته'),
  dictionary('فرهنگ شخصی'),
  pointing('حرکت پیشنهادی'),
  chain('سند نقل'),
  body('متن نقل'),
  commentary('نظر شارح'),
  attribution('انتساب اثر'),
  written('تاریخ تألیف'),
  copyDate('تاریخ نسخه'),
  eventDate('تاریخ واقعه'),
  variant('اختلاف نسخه'),
  author('توضیح مؤلف'),
  inference('استنباط خواننده');

  final String label;
  const MarkKind(this.label);
  bool get linked => this == variant || this == commentary;
}

String _context(PageCitation r, bool before) {
  final chars = r.pageText.runes;
  return String.fromCharCodes(
    before
        ? chars.take(r.start).skip((r.start - 24).clamp(0, r.start))
        : chars.skip(r.end).take(24),
  );
}

Map<String, Object> _location(PageCitation ref) => {
  ...ref.toJson(),
  'before': _context(ref, true),
  'after': _context(ref, false),
};
PageCitation _locate(Map row, Map<String, LocalBook> books) {
  final r = PageCitation.read(row, books);
  if (_context(r, true) != row['before'] ||
      _context(r, false) != row['after']) {
    throw const FormatException('changed source');
  }
  return r;
}

class ReadingMark {
  final MarkKind kind;
  final PageCitation ref;
  final PageCitation? other;
  final String text;
  ReadingMark(this.kind, this.ref, this.text, {this.other}) {
    if (kind.linked != (other != null) ||
        text.trim().isEmpty ||
        text.length > 16384 ||
        (kind == MarkKind.variant && other!.book.edition == ref.book.edition)) {
      throw const FormatException('missing text or invalid link');
    }
    if (kind == MarkKind.pointing) {
      String bare(String s) =>
          s.replaceAll(RegExp(r'[\u064b-\u0652\u0670]'), '');
      if (bare(text) != bare(ref.quote) || bare(text).isEmpty) {
        throw const FormatException('changed base text');
      }
    }
  }
  Map<String, Object> toJson() => {
    'kind': kind.name,
    'ref': _location(ref),
    'text': text,
    if (other != null) 'other': _location(other!),
  };
  factory ReadingMark.read(Map data, Map<String, LocalBook> books) =>
      ReadingMark(
        MarkKind.values.firstWhere(
          (m) => m.name == data['kind'],
          orElse: () => throw const FormatException(),
        ),
        _locate(data['ref'], books),
        data['text'],
        other: data['other'] == null ? null : _locate(data['other'], books),
      );
}

class ReadingDesk {
  PageCitation? pinned;
  final _marks = <ReadingMark>[];
  List<ReadingMark> get marks => List.unmodifiable(_marks);
  void add(ReadingMark entry) => _marks.add(entry);
  void remove(ReadingMark entry) => _marks.remove(entry);
  Iterable<ReadingMark> forPage(LocalBook book, int page) {
    bool matches(PageCitation? r) =>
        r?.book.edition == book.edition && r?.page == page;
    return _marks.where((m) => matches(m.ref) || matches(m.other));
  }

  Map<String, Object> toJson() => {
    'version': 1,
    'annotations': _marks.map((m) => m.toJson()).toList(),
  };
  ReadingDesk();
  factory ReadingDesk.read(Map data, Map<String, LocalBook> books) {
    if (data['version'] != 1 ||
        data['annotations'] is! List ||
        (data['annotations'] as List).length > 10000) {
      throw const FormatException();
    }
    final d = ReadingDesk();
    for (final row in data['annotations']) {
      d.add(ReadingMark.read(row, books));
    }
    return d;
  }
}
