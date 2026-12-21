import 'dart:convert';
import 'dart:typed_data';

Never _invalid() =>
    throw const FormatException('Invalid local source or citation');
String _text(Object? v) => v is String && v.trim().isNotEmpty ? v : _invalid();
T _choice<T extends Enum>(List<T> values, Object? value) =>
    values.firstWhere((v) => v.name == value, orElse: _invalid);

class BookPage {
  final String raw, image;
  final String? correction;
  final List<({String char, num confidence})> boxes;
  BookPage._(Map row)
    : raw = row['raw'] as String,
      image = row['image'] as String,
      correction = row['correction'] as String?,
      boxes = List.unmodifiable([
        for (final box in row['boxes'] ?? [])
          (char: _text(box['char']), confidence: box['confidence'] as num),
      ]) {
    if (image.isNotEmpty) imageData();
    if (boxes.any(
      (b) => !b.confidence.isFinite || b.confidence < 0 || b.confidence > 100,
    )) {
      _invalid();
    }
  }

  Uint8List imageData() {
    final bytes = base64Decode(image);
    if (bytes.length < 33 || !image.startsWith('iVBORw0KGgo')) _invalid();
    final data = ByteData.sublistView(bytes);
    final w = data.getUint32(16), h = data.getUint32(20);
    if (w < 1 || h < 1 || w * h > 16000000) _invalid();
    return bytes;
  }
}

class LocalBook {
  final String edition;
  final List<BookPage> pages;
  LocalBook.fromJson(Map data)
    : edition = _text(data['edition']),
      pages = List.unmodifiable([
        for (final row in data['pages']) BookPage._(row),
      ]) {
    if (data['version'] != 1 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(edition) ||
        pages.isEmpty ||
        pages.length > 512) {
      _invalid();
    }
  }
  BookPage page(int n) =>
      n >= 1 && n <= pages.length ? pages[n - 1] : _invalid();
}

/// Offsets count Unicode scalars, the same unit as tools/book.py.
class PageCitation {
  final LocalBook book;
  final int page, start;
  final String quote;
  String get pageText => book.page(page).raw;
  int get end => start + quote.runes.length;
  PageCitation(this.book, this.page, this.start, this.quote) {
    if (start < 0 ||
        quote.trim().isEmpty ||
        end > pageText.runes.length ||
        String.fromCharCodes(pageText.runes.skip(start).take(end - start)) !=
            quote) {
      _invalid();
    }
  }
  factory PageCitation.read(Map data, Map<String, LocalBook> books) {
    final book = books[data['edition']] ?? _invalid();
    if (book.edition != data['edition']) _invalid();
    return PageCitation(
      book,
      data['page'] as int,
      data['start'] as int,
      _text(data['quote']),
    );
  }

  Map<String, Object> toJson() => {
    'edition': book.edition,
    'page': page,
    'start': start,
    'quote': quote,
  };
}

enum Tongue {
  ar('عربی'),
  fa('فارسی'),
  he('عبری'),
  arc('آرامی'),
  syr('سریانی');

  final String label;
  const Tongue(this.label);
}

enum Confidence {
  unknown('حل‌نشده'),
  low('کم'),
  medium('متوسط'),
  high('زیاد');

  final String label;
  const Confidence(this.label);
}

enum Origin {
  derivation('اشتقاق'),
  cognate('هم‌ریشگی'),
  loan('وام‌گیری'),
  calque('ترجمهٔ قرضی'),
  coincidence('شباهت تصادفی'),
  semanticShift('تحول معنا'),
  origin('خاستگاه تاریخی');

  final String label;
  const Origin(this.label);
}

(int, int)? _date(Object? date) {
  if (date == null) return null;
  if (date case [int first, int last] when first <= last) return (first, last);
  _invalid();
}

class Witness {
  final String id, form, transcription, context, basis;
  final Tongue language;
  final PageCitation ref;
  final (int, int)? years;
  final Confidence confidence;
  Witness._(Map data, Map<String, LocalBook> books)
    : id = _text(data['id']),
      form = _text(data['form']),
      language = _choice(Tongue.values, data['language']),
      transcription = _text(data['transcription']),
      context = _text(data['context']),
      basis = _text(data['basis']),
      years = _date(data['years']),
      confidence = _choice(Confidence.values, data['confidence']),
      ref = PageCitation.read(data['ref'], books) {
    if (!ref.quote.contains(form)) _invalid();
  }
}

class EtymologyHypothesis {
  final Witness from, to;
  final PageCitation ref, counter;
  final Origin type;
  final String contact, sound, objection;
  final Confidence confidence;
  final List<(Witness, Witness)> comparisons;
  EtymologyHypothesis._(
    Map data,
    Map<String, Witness> events,
    Map<String, LocalBook> books,
  ) : from = events[data['from']] ?? _invalid(),
      to = events[data['to']] ?? _invalid(),
      ref = PageCitation.read(data['ref'], books),
      counter = PageCitation.read(data['counter'], books),
      type = _choice(Origin.values, data['type']),
      confidence = _choice(Confidence.values, data['confidence']),
      contact = _text(data['contact']),
      sound = _text(data['sound']),
      objection = _text(data['objection']),
      comparisons = List.unmodifiable(_pairs(data['pairs'] ?? [], events)) {
    if (from == to ||
        comparisons.any(
          (p) => p.$1.language != from.language || p.$2.language != to.language,
        )) {
      _invalid();
    }
  }

  static Iterable<(Witness, Witness)> _pairs(
    List ids,
    Map<String, Witness> events,
  ) sync* {
    if (ids.length.isOdd) _invalid();
    for (var i = 0; i < ids.length; i += 2) {
      yield (events[ids[i]] ?? _invalid(), events[ids[i + 1]] ?? _invalid());
    }
  }

  // Do not infer a historical origin from the ordering of surviving sources.
  bool get chronologyWarning =>
      from.years == null || to.years == null || from.years!.$2 > to.years!.$1;
  bool get unresolved =>
      confidence == Confidence.unknown ||
      ((type == Origin.loan || type == Origin.calque) &&
          (chronologyWarning || contact == '?')) ||
      (type == Origin.cognate &&
          (sound == '?' ||
              comparisons.map((p) => p.$1.form).toSet().length < 2 ||
              comparisons.map((p) => p.$2.form).toSet().length < 2));
}

class Timeline {
  final String sense;
  final List<Witness> events;
  final List<EtymologyHypothesis> claims;
  Timeline._(this.sense, this.events, this.claims);
  factory Timeline.fromJson(Map data, Map<String, LocalBook> books) {
    if (data['version'] != 1) _invalid();
    final events = <String, Witness>{};
    for (final row in data['witnesses']) {
      final w = Witness._(row, books);
      if (events.containsKey(w.id)) _invalid();
      events[w.id] = w;
    }
    if (events.isEmpty) _invalid();
    final ordered = events.values.toList()
      ..sort((a, b) {
        if ((a.years == null) != (b.years == null)) {
          return a.years == null ? 1 : -1;
        }
        final result = (a.years?.$1 ?? 0).compareTo(b.years?.$1 ?? 0);
        return result != 0 ? result : a.id.compareTo(b.id);
      });
    return Timeline._(
      _text(data['sense']),
      List.unmodifiable(ordered),
      List.unmodifiable([
        for (final row in data['claims'])
          EtymologyHypothesis._(row, events, books),
      ]),
    );
  }
}
