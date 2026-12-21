import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';
import 'history.dart';

String _name(Rhetoric technique) => switch (technique) {
  Rhetoric.meaning => 'معانی',
  Rhetoric.expression => 'بیان',
  Rhetoric.ornament => 'بدیع',
  Rhetoric.figurative => 'مجاز',
  Rhetoric.ellipsis => 'حذف',
  Rhetoric.fronting => 'تقدیم',
  Rhetoric.brevity => 'ایجاز',
  Rhetoric.expansion => 'اطناب',
  Rhetoric.metaphor => 'استعاره',
};

class ContrastView extends StatefulWidget {
  final WorkshopSources sources;
  const ContrastView(this.sources, {super.key});
  @override
  State<ContrastView> createState() => _ContrastState();
}

class _ContrastState extends State<ContrastView> {
  final shown = <int>{};
  bool passive = false;
  @override
  Widget build(BuildContext context) {
    Widget link(PageCitation c) =>
        TextButton(onPressed: () => showPage(context, c), child: Text(c.quote));
    final data = widget.sources;
    final present = data.contrasts.map((c) => c.item.technique).toSet();
    final missing = Rhetoric.values.where((r) => !present.contains(r));
    return Scaffold(
      appBar: AppBar(title: const Text('کارگاه شواهد')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'پروندهٔ شخصی بازبینی‌نشده · متن هر شاهد را لمس کن تا جای آن را در صفحه ببینی. این کارگاه امتیاز ندارد.',
          ),
          if (data.tables.isNotEmpty) ...[
            SwitchListTile(
              title: const Text('نمایش صورت مجهول'),
              value: passive,
              onChanged: (v) => setState(() => passive = v),
            ),
            for (final p in data.tables)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      const Text('وزن ثبت‌شده'),
                      link(p.pattern),
                      for (final entry in p.forms.entries)
                        Row(
                          children: [
                            Expanded(child: Text(entry.key)),
                            Expanded(
                              child: link(
                                passive
                                    ? entry.value.passive
                                    : entry.value.active,
                              ),
                            ),
                          ],
                        ),
                      const Text('مشتق‌ها'),
                      Wrap(children: p.derivatives.map(link).toList()),
                    ],
                  ),
                ),
              ),
          ],
          if (data.contrasts.isNotEmpty)
            const Text(
              'دو صورت را بخوان. چه چیزی عوض شده و چه اثری بر معنی دارد؟',
            ),
          for (final (i, c) in data.contrasts.indexed)
            ExpansionTile(
              title: Text(_name(c.item.technique)),
              children: [
                const Text('صورت نخست'),
                link(c.before),
                const Text('صورت دوم'),
                link(c.after),
                OutlinedButton(
                  onPressed: () => setState(() {
                    if (!shown.add(i)) shown.remove(i);
                  }),
                  child: Text(
                    shown.contains(i) ? 'پنهان کردن توضیح' : 'دیدن توضیح',
                  ),
                ),
                if (shown.contains(i)) link(c.explanation),
              ],
            ),
          if (missing.isNotEmpty)
            Text('بدون شاهد در این پرونده · ${missing.map(_name).join('، ')}'),
        ],
      ),
    );
  }
}
