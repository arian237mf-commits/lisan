import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';

String digits(int n) => n
    .toString()
    .split('')
    .map((c) => c == '-' ? c : '۰۱۲۳۴۵۶۷۸۹'[int.parse(c)])
    .join();

void showPage(BuildContext context, PageCitation ref) {
  final text = ref.pageText.runes;
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('صفحهٔ ${digits(ref.page)}')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('ویرایش محلی'),
            SelectableText(ref.book.edition, textDirection: TextDirection.ltr),
            Text('بازهٔ ${digits(ref.start)} تا ${digits(ref.end)}'),
            const Divider(),
            SelectableText.rich(
              TextSpan(
                children: [
                  TextSpan(text: String.fromCharCodes(text.take(ref.start))),
                  TextSpan(
                    text: ref.quote,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      decoration: TextDecoration.underline,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.secondaryContainer,
                    ),
                  ),
                  TextSpan(text: String.fromCharCodes(text.skip(ref.end))),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class HistoryView extends StatelessWidget {
  const HistoryView(this.timeline, {super.key});
  final Timeline timeline;
  @override
  Widget build(BuildContext context) {
    final t = timeline;
    Widget link(String label, PageCitation ref) => TextButton(
      onPressed: () => showPage(context, ref),
      child: Text('$label · صفحهٔ ${digits(ref.page)}'),
    );
    String year(Witness w) => w.years == null
        ? 'تاریخ نامعلوم'
        : '${digits(w.years!.$1)} تا ${digits(w.years!.$2)}';
    return Scaffold(
      appBar: AppBar(title: Text(t.sense)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'خط زمان شاهدها',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const Text(
            'پروندهٔ شخصی و بازبینی‌نشده است. نخستین شاهد موجود تاریخ پیدایش نیست. برای دیدن منبع، روی شاهد بزن.',
          ),
          for (final w in t.events)
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(
                '${w.language.label} · ${w.form} · ${w.transcription}',
              ),
              subtitle: Text(
                '${year(w)} · ${w.basis} · اطمینان ${w.confidence.label}\n${w.context}',
              ),
              onTap: () => showPage(context, w.ref),
            ),
          const Divider(),
          Text('فرضیه‌های رقیب', style: Theme.of(context).textTheme.titleLarge),
          if (t.claims.isEmpty) const Text('هنوز تحلیلی ثبت نشده است.'),
          for (final c in t.claims)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${c.type.label} · ${c.from.form} ← ${c.to.form}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('اطمینان پیشنهادی ${c.confidence.label}'),
                    if (c.unresolved)
                      const Text('حل‌نشده · شواهد فعلی کافی نیست.'),
                    if (c.chronologyWarning)
                      const Text('ترتیب زمانی این جهت روشن نیست.'),
                    Text(
                      'تماس و مسیر انتقال · ${c.contact}\nتطابق آوایی · ${c.sound}',
                    ),
                    for (final p in c.comparisons)
                      Wrap(
                        children: [
                          link(p.$1.form, p.$1.ref),
                          link(p.$2.form, p.$2.ref),
                        ],
                      ),
                    link('شاهد فرضیه', c.ref),
                    Text('نظر مخالف · ${c.objection}'),
                    link('شاهد نقض', c.counter),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
