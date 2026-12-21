import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';

/// Authoring examples only. The kit does not license a dialect recording.
Lexicon demoGraph() {
  final g = Lexicon();
  const ref = 'docs/bridges.md · چهار کاربرد یک مفهوم';
  void group(
    String topic,
    List<String> forms,
    List<String> roots,
    int section,
    Link kind,
  ) {
    final ids = <String>[];
    for (final (i, f) in forms.indexed) {
      final id = '$section:$topic:$i';
      final source = '$ref · $section';
      g.add(
        Entry(id, NodeKind.sense, f, source, {
          if (section != 3) Detail.context: topic,
          if (roots.isNotEmpty) Detail.root: roots[i],
          if (section == 1)
            Detail.register: i == 0 ? 'فصیح' : 'گفتاری · شاهد شهری موجود نیست',
          if (section == 3)
            Detail.context: i == 0
                ? 'دفتر · آیا منظور نوشت‌افزار است؟ نیازمند شاهد'
                : 'دفتر · آیا منظور محل کار است؟ نیازمند شاهد',
        }),
      );
      for (final other in ids) {
        g.link(other, id, kind, source);
        g.link(id, other, kind, source);
      }
      ids.add(id);
    }
  }

  group('رفتن', ['ذَهَبَ', 'راح'], ['ذ ه ب', 'ر و ح'], 1, Link.sameSense);
  group(
    'علم',
    ['عِلْم', 'عَلِمَ', 'عَلَّمَ', 'تَعَلَّمَ'],
    List.filled(4, 'ع ل م'),
    2,
    Link.derived,
  );
  group(
    'نوشتن',
    ['كَتَبَ', 'كِتَاب', 'كَاتِب', 'مَكْتَبَة'],
    List.filled(4, 'ک ت ب'),
    2,
    Link.derived,
  );
  group('دفتر', ['دفتر', 'دفتر'], [], 3, Link.contrasts);
  return g;
}

class LexiconView extends StatefulWidget {
  const LexiconView({super.key});
  @override
  State<LexiconView> createState() => _LexiconViewState();
}

class _LexiconViewState extends State<LexiconView> {
  final graph = demoGraph();
  String term = '';
  Entry? selected;
  @override
  Widget build(BuildContext context) {
    final n = selected;
    final items = graph.search(term).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('گشت واژگان')),
        body: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'پیش‌نویس کیت · ریشه‌ها پیشنهادی‌اند. دادهٔ بی‌شاهد برای ارزیابی به کار نمی‌رود.',
              ),
            ),
            TextField(
              decoration: const InputDecoration(
                labelText: 'جست‌وجوی واژه، ریشه، بافت یا شاهد',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() {
                term = v;
                selected = null;
              }),
            ),
            if (n == null)
              Expanded(
                child: items.isEmpty
                    ? const Center(child: Text('مدخلی پیدا نشد.'))
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (_, i) => ListTile(
                          title: Text(items[i].label),
                          subtitle: Text(items[i].fields.values.join(' · ')),
                          onTap: () => setState(() => selected = items[i]),
                        ),
                      ),
              )
            else
              Expanded(
                child: ListView(
                  children: [
                    TextButton(
                      onPressed: () => setState(() => selected = null),
                      child: const Text('بازگشت به فهرست'),
                    ),
                    ListTile(title: Text(n.label), subtitle: Text(n.source)),
                    for (final edge in graph.edges(n.id))
                      ListTile(
                        title: Text(
                          '${edge.type.label} ← ${graph[edge.target].label}',
                        ),
                        subtitle: Text(edge.source),
                        onTap: () =>
                            setState(() => selected = graph[edge.target]),
                      ),
                    for (final k in Detail.values)
                      ListTile(
                        title: Text(k.label),
                        subtitle: Text(
                          n.fields[k] ?? 'هنوز شاهدی ثبت نشده است.',
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
