import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:learning_core/learning_core.dart';

enum ReadingLayer {
  transcription('رونویسی مصحح'),
  conjecture('حدس'),
  correction('تصحیح دستی'),
  variant('اختلاف ضبط');

  final String label;
  const ReadingLayer(this.label);
}

class FolioPoint {
  final LocalBook book;
  final int page, x, y, width, height;
  final String digest;
  FolioPoint._(
    this.book,
    this.page,
    this.x,
    this.y,
    this.width,
    this.height,
    this.digest,
  );
  Map<String, Object> _json(String authority) => {
    'edition': book.edition,
    'page': page,
    'x': x,
    'y': y,
    'digest': digest,
    'authority': authority,
  };
}

typedef FolioReading = ({
  FolioPoint at,
  ReadingLayer layer,
  String text,
  FolioPoint? other,
});

class Collation {
  final _allowed = <LocalBook, String>{};
  final _index = <BookPage, ({String digest, int w, int h})>{};
  final _rows = <FolioReading>[];
  FolioPoint? pinned;
  List<FolioReading> get rows => List.unmodifiable(_rows);
  void permit(LocalBook book, String authority) {
    if (authority.trim().isEmpty ||
        authority.length > 512 ||
        !book.pages.any((p) => p.image.isNotEmpty)) {
      throw const FormatException();
    }
    _allowed[book] = authority;
  }

  void revoke(LocalBook book) {
    _allowed.remove(book);
    if (pinned?.book == book) pinned = null;
  }

  String authority(LocalBook book) =>
      _allowed[book] ?? (throw StateError('permission required'));
  bool permitted(LocalBook book) => _allowed.containsKey(book);
  FolioPoint point(LocalBook book, int page, int x, int y) {
    authority(book);
    final src = book.page(page);
    final index = _index.putIfAbsent(src, () {
      final bytes = src.imageData();
      final data = ByteData.sublistView(bytes);
      return (
        digest: sha256.convert(bytes).toString(),
        w: data.getUint32(16),
        h: data.getUint32(20),
      );
    });
    if (x < 0 || y < 0 || x >= index.w || y >= index.h) {
      throw const FormatException('outside image');
    }
    return FolioPoint._(book, page, x, y, index.w, index.h, index.digest);
  }

  void record(
    FolioPoint at,
    ReadingLayer layer,
    String text, {
    FolioPoint? other,
  }) {
    authority(at.book);
    if (other != null) authority(other.book);
    if ((other != null) != (layer == ReadingLayer.variant) ||
        other?.book.edition == at.book.edition ||
        text.trim().isEmpty ||
        text.length > 8192) {
      throw const FormatException();
    }
    _rows.add((at: at, layer: layer, text: text, other: other));
  }

  void remove(FolioReading row) => _rows.remove(row);

  List<Map<String, Object>> export() => [
    for (final row in _rows)
      {
        'at': row.at._json(authority(row.at.book)),
        'layer': row.layer.name,
        'text': row.text,
        if (row.other case final p?) 'other': p._json(authority(p.book)),
      },
  ];
  void import(List json, Map<String, LocalBook> books) {
    if (json.length > 10000) throw const FormatException();
    FolioPoint read(Map row) {
      final source = books[row['edition']] ?? (throw const FormatException());
      if (source.edition != row['edition'] ||
          authority(source) != row['authority']) {
        throw const FormatException('rights changed');
      }
      final p = point(source, row['page'], row['x'], row['y']);
      if (p.digest != row['digest']) {
        throw const FormatException('image changed');
      }
      return p;
    }

    final staged = Collation().._allowed.addAll(_allowed);
    for (final row in json) {
      final type = ReadingLayer.values.firstWhere(
        (v) => v.name == row['layer'],
        orElse: () => throw const FormatException(),
      );
      staged.record(
        read(row['at']),
        type,
        row['text'],
        other: row['other'] == null ? null : read(row['other']),
      );
    }
    _rows.addAll(staged._rows);
  }
}
