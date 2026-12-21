import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';
import 'history.dart';

class ReaderView extends StatefulWidget {
  const ReaderView(this.book, this.desk, {super.key});
  final LocalBook book;
  final ReadingDesk desk;
  @override
  State<ReaderView> createState() => _ReaderState();
}

class _ReaderState extends State<ReaderView> {
  int page = 1, mode = 0;
  bool pointing = true;
  PageCitation? selected;
  ReadingDesk get desk => widget.desk;
  LocalBook get book => widget.book;
  BookPage get source => book.page(page);
  void change(int n) => setState(() {
    page = n;
    selected = null;
  });
  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  void bookmark() {
    final raw = source.raw;
    if (raw.trim().isEmpty) {
      message('برای نشانک متنی، متن یا OCR لازم است.');
      return;
    }
    final start = raw.runes
        .takeWhile((r) => String.fromCharCode(r).trim().isEmpty)
        .length;
    final quote = String.fromCharCodes(raw.runes.skip(start).take(48));
    setState(
      () => desk.add(
        ReadingMark(
          MarkKind.bookmark,
          PageCitation(book, page, start, quote),
          'صفحهٔ ${digits(page)}',
        ),
      ),
    );
    message('نشانک در دفتر محلی ثبت شد.');
  }

  Future<void> annotate(PageCitation r) async {
    var kind = MarkKind.note;
    var text = '';
    String? error;
    final entry = await showDialog<ReadingMark>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('ثبت برای عبارت انتخابی'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(r.quote, maxLines: 3, overflow: TextOverflow.ellipsis),
                DropdownButton<MarkKind>(
                  isExpanded: true,
                  value: kind,
                  items: [
                    for (final k in MarkKind.values)
                      DropdownMenuItem(value: k, child: Text(k.label)),
                  ],
                  onChanged: (v) => update(() {
                    kind = v!;
                    error = null;
                  }),
                ),
                if (kind.linked)
                  Text(
                    desk.pinned == null
                        ? 'ابتدا عبارت متن مرجع را برای مقایسه نگه دار.'
                        : 'مرجع · ${desk.pinned!.quote}',
                  ),
                TextField(
                  maxLines: 3,
                  onChanged: (v) => text = v,
                  decoration: InputDecoration(
                    labelText: kind == MarkKind.pointing
                        ? 'عبارت با حرکت'
                        : kind == MarkKind.commentary
                        ? 'نام شارح و توضیح'
                        : 'توضیح شخصی',
                  ),
                ),
                if (error != null) Text(error!),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('لغو'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final simple =
                      kind == MarkKind.bookmark || kind == MarkKind.highlight;
                  final entry = ReadingMark(
                    kind,
                    r,
                    simple && text.trim().isEmpty ? kind.label : text,
                    other: kind.linked ? desk.pinned : null,
                  );
                  Navigator.pop(ctx, entry);
                } on FormatException {
                  update(
                    () => error =
                        'متن، یکسان بودن حروف یا انتخاب نسخهٔ دوم را بررسی کن.',
                  );
                }
              },
              child: const Text('ثبت'),
            ),
          ],
        ),
      ),
    );
    if (mounted && entry != null) setState(() => desk.add(entry));
  }

  Widget citation(PageCitation r) => TextButton(
    onPressed: () => showPage(context, r),
    child: Text(
      '${r.book.edition.substring(0, 8)} · صفحهٔ ${digits(r.page)} · ${r.quote}',
    ),
  );

  Widget mark(ReadingMark m) => Card(
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  m.kind.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'حذف از دفتر',
                onPressed: () {
                  setState(() => desk.remove(m));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text('از دفتر برداشته شد.'),
                      action: SnackBarAction(
                        label: 'برگردان',
                        onPressed: () {
                          desk.add(m);
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          Wrap(
            children: [
              citation(m.ref),
              if (m.other != null) citation(m.other!),
            ],
          ),
          SelectableText(m.text),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final here = desk.forPage(book, page).toList();
    final r = selected;
    final highlights =
        here
            .where((m) => m.kind == MarkKind.highlight)
            .map((m) => m.ref)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    final text = source.raw.runes.toList();
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final h in highlights) {
      if (h.end <= cursor) continue;
      if (cursor < h.start) {
        spans.add(TextSpan(text: String.fromCharCodes(text, cursor, h.start)));
        cursor = h.start;
      }
      spans.add(
        TextSpan(
          text: String.fromCharCodes(text, cursor, h.end),
          style: TextStyle(
            backgroundColor: Theme.of(context).colorScheme.tertiaryContainer,
            decoration: TextDecoration.underline,
          ),
        ),
      );
      cursor = h.end;
    }
    spans.add(TextSpan(text: String.fromCharCodes(text, cursor)));
    final annotations = [
      for (final m in here)
        if (m.kind == MarkKind.pointing
            ? pointing
            : mode == 2 || m.kind.index <= MarkKind.dictionary.index)
          mark(m),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text('صفحهٔ ${digits(page)} از ${digits(book.pages.length)}'),
        actions: [
          IconButton(
            tooltip: 'صفحهٔ قبل',
            onPressed: page == 1 ? null : () => change(page - 1),
            icon: const Icon(Icons.navigate_before),
          ),
          IconButton(
            tooltip: 'نشانک صفحه',
            onPressed: bookmark,
            icon: const Icon(Icons.bookmark_add_outlined),
          ),
          IconButton(
            tooltip: 'صفحهٔ بعد',
            onPressed: page == book.pages.length
                ? null
                : () => change(page + 1),
            icon: const Icon(Icons.navigate_next),
          ),
        ],
      ),
      body: ListView(
        key: ValueKey(page),
        padding: const EdgeInsets.all(12),
        children: [
          Wrap(
            spacing: 6,
            children: [
              for (final (i, name) in [
                'آموزشی',
                'نیمه‌مستقل',
                'پژوهشی',
              ].indexed)
                ChoiceChip(
                  label: Text(name),
                  selected: i == mode,
                  onSelected: (_) => setState(() {
                    mode = i;
                    pointing = i == 0;
                  }),
                ),
            ],
          ),
          if (mode == 0)
            const Text(
              'واژه را انتخاب کن تا آن را به فرهنگ شخصی، حاشیه یا مقایسه اضافه کنی.',
            ),
          if (mode == 2)
            const Text(
              'تحلیل زبانی دربارهٔ اعتبار روایت داوری نمی‌کند. تاریخ واقعه، تألیف و نسخه را جدا ثبت کن.',
            ),
          SwitchListTile(
            title: const Text('نمایش حرکت پیشنهادی'),
            value: pointing,
            onChanged: (v) => setState(() => pointing = v),
          ),
          if (desk.pinned case final p?)
            ListTile(
              title: Text('مرجع مقایسه · ${p.quote}'),
              trailing: IconButton(
                tooltip: 'رها کردن',
                onPressed: () => setState(() => desk.pinned = null),
                icon: const Icon(Icons.close),
              ),
            ),
          if (source.image.isNotEmpty)
            InteractiveViewer(
              child: Image.memory(
                source.imageData(),
                semanticLabel: 'تصویر صفحه',
                errorBuilder: (_, _, _) => const Text('تصویر خوانده نشد.'),
              ),
            ),
          SelectableText.rich(
            TextSpan(children: spans),
            style: TextStyle(fontSize: mode == 0 ? 26 : 21, height: 1.9),
            onSelectionChanged: (s, _) {
              PageCitation? next;
              if (s.isValid && !s.isCollapsed && s.end <= source.raw.length) {
                final quote = source.raw.substring(s.start, s.end);
                if (quote.trim().isNotEmpty) {
                  try {
                    next = PageCitation(
                      book,
                      page,
                      source.raw.substring(0, s.start).runes.length,
                      quote,
                    );
                  } on FormatException {
                    return;
                  }
                }
              }
              if (next != null) setState(() => selected = next);
            },
          ),
          if (r != null)
            Wrap(
              children: [
                TextButton(
                  onPressed: () => annotate(r),
                  child: const Text('یادداشت و تحلیل'),
                ),
                TextButton(
                  onPressed: () => setState(() => desk.pinned = r),
                  child: const Text('نگه‌داشتن برای مقایسه'),
                ),
              ],
            ),
          if (source.correction != null)
            ListTile(
              title: const Text('اصلاح شخصی'),
              subtitle: SelectableText(source.correction!),
            ),
          if (source.boxes.isNotEmpty)
            ExpansionTile(
              title: const Text('اطمینان تشخیص نویسه'),
              children: [
                Text(
                  source.boxes
                      .map(
                        (b) => '${b.char} (${b.confidence.toStringAsFixed(1)})',
                      )
                      .join(' '),
                ),
              ],
            ),
          if (mode == 1)
            ExpansionTile(
              title: const Text('آشکار کردن حاشیه‌ها'),
              children: annotations,
            )
          else
            ...annotations,
        ],
      ),
    );
  }
}
