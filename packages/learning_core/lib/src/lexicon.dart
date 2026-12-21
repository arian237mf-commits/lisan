import 'dart:collection';

enum NodeKind {
  concept,
  lexeme,
  sense,
  form,
  root,
  pattern,
  rule,
  phone,
  passage,
  source,
  task,
}

enum Detail {
  form('صورت'),
  root('ریشه'),
  pattern('وزن'),
  pronunciation('تلفظ'),
  derivative('مشتق'),
  context('بافت'),
  synonym('مترادف'),
  opposite('متضاد'),
  collocate('هم‌نشین'),
  register('گونه'),
  frequency('بسامد'),
  stem('بن'),
  local('معادل محلی'),
  date('تاریخ');

  const Detail(this.label);
  final String label;
}

enum Link {
  prerequisite('پیش‌نیاز'),
  sameSense('هم‌معنا در موقعیت'),
  derived('هم‌خانواده'),
  realizes('صورت'),
  contrasts('تقابل'),
  attested('شاهد'),
  related('ارتباط معنایی'),
  cognate('هم‌ریشهٔ پیشنهادی'),
  borrowed('وام‌گیری پیشنهادی');

  const Link(this.label);
  final String label;
}

String _key(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\p{M}|ـ', unicode: true), '')
    .replaceAll('ك', 'ک')
    .replaceAll('ي', 'ی')
    .trim();

class Entry {
  final String id, label, source;
  final NodeKind kind;
  final Map<Detail, String> fields;
  final String searchKey;
  Entry(
    this.id,
    this.kind,
    this.label,
    this.source,
    Map<Detail, String> details,
  ) : fields = Map.unmodifiable(details),
      searchKey = _key([label, source, ...details.values].join(' ')) {
    if ([id, label, source].any((s) => s.trim().isEmpty)) {
      throw const FormatException('empty entry');
    }
  }
  String? get root => fields[Detail.root];
}

typedef Edge = ({String target, Link type, String source});

class Lexicon {
  final _nodes = <String, Entry>{};
  final _edges = <String, Set<Edge>>{};
  void add(Entry e) {
    if (_nodes.containsKey(e.id)) {
      throw const FormatException('duplicate entry');
    }
    _nodes[e.id] = e;
  }

  Entry operator [](String id) =>
      _nodes[id] ?? (throw const FormatException('unknown entry'));
  Set<Edge> edges(String id) => Set.unmodifiable(_edges[id] ?? const <Edge>{});
  void link(String from, String to, Link type, String source) {
    if (!_nodes.containsKey(from) ||
        !_nodes.containsKey(to) ||
        from == to ||
        source.trim().isEmpty) {
      throw const FormatException('invalid relation');
    }
    if (type == Link.prerequisite) {
      final q = [to], seen = <String>{};
      while (q.isNotEmpty) {
        final current = q.removeLast();
        if (current == from) throw const FormatException('prerequisite cycle');
        if (seen.add(current)) {
          q.addAll(
            edges(current).where((e) => e.type == type).map((e) => e.target),
          );
        }
      }
    }
    _edges.putIfAbsent(from, () => {}).add((
      target: to,
      type: type,
      source: source,
    ));
  }

  Iterable<Entry> search(String text) {
    final key = _key(text);
    return _nodes.values.where(
      (n) =>
          n.searchKey.contains(key) ||
          edges(n.id).any((e) => _key(e.source).contains(key)),
    );
  }

  Iterable<Entry> near(String id, {int depth = 2}) sync* {
    final q = Queue<(String, int)>()..add((id, 0));
    final seen = {id};
    while (q.isNotEmpty) {
      final (current, d) = q.removeFirst();
      if (d >= depth.clamp(0, 2)) continue;
      for (final e in edges(current)) {
        if (!seen.add(e.target)) continue;
        yield this[e.target];
        q.add((e.target, d + 1));
      }
    }
  }
}
