import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';
import 'package:local_store/local_store.dart';
import 'history.dart';

class ManuscriptView extends StatefulWidget {
  final LocalBook book;
  final Collation desk;
  final FolioPoint? initial;
  const ManuscriptView(this.book, this.desk, {super.key, this.initial});
  @override
  State<ManuscriptView> createState() => _ManuscriptState();
}

class _ManuscriptState extends State<ManuscriptView> {
  final note = TextEditingController();
  final scroll = ScrollController();
  final zoom = TransformationController();
  ReadingLayer layer = ReadingLayer.transcription;
  Collation get desk => widget.desk;
  late FolioPoint at;
  @override
  void initState() {
    super.initState();
    final page = widget.book.pages.indexWhere((p) => p.image.isNotEmpty) + 1;
    at = widget.initial ?? desk.point(widget.book, page, 0, 0);
  }

  @override
  void dispose() {
    scroll.dispose();
    note.dispose();
    zoom.dispose();
    super.dispose();
  }

  void go(FolioPoint p) {
    setState(() {
      at = p;
      zoom.value = Matrix4.identity();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  String position(FolioPoint p) =>
      '${p.book.edition.substring(0, 8)} · ص ${digits(p.page)} · x=${p.x} · y=${p.y}';

  @override
  Widget build(BuildContext context) {
    final book = at.book;
    final pinned = desk.pinned;
    final marker = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text('بررسی نسخهٔ خطی')),
      body: ListView(
        controller: scroll,
        padding: const EdgeInsets.all(12),
        children: [
          Text('مبنای اجازهٔ شخصی · ${desk.authority(book)}'),
          Text(position(at), textDirection: TextDirection.ltr),
          DropdownButton<int>(
            value: at.page,
            isExpanded: true,
            items: [
              for (final (i, page) in book.pages.indexed)
                if (page.image.isNotEmpty)
                  DropdownMenuItem(
                    value: i + 1,
                    child: Text('تصویر صفحهٔ ${digits(i + 1)}'),
                  ),
            ],
            onChanged: (n) => go(desk.point(book, n!, 0, 0)),
          ),
          LayoutBuilder(
            builder: (ctx, c) {
              final width = c.maxWidth, height = width * at.height / at.width;
              return InteractiveViewer(
                transformationController: zoom,
                maxScale: 12,
                child: GestureDetector(
                  key: const Key('folio'),
                  onTapUp: (d) {
                    final x = (at.width * d.localPosition.dx / width)
                        .floor()
                        .clamp(0, at.width - 1);
                    final y = (at.height * d.localPosition.dy / height)
                        .floor()
                        .clamp(0, at.height - 1);
                    setState(() => at = desk.point(book, at.page, x, y));
                  },
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        Positioned.fill(
                          child: Image.memory(
                            book.page(at.page).imageData(),
                            fit: BoxFit.fill,
                            semanticLabel: 'تصویر نسخه',
                            errorBuilder: (_, _, _) =>
                                const Text('خطا در نمایش تصویر'),
                          ),
                        ),
                        Positioned(
                          left: width * (at.x + 0.5) / at.width - 12,
                          top: height * (at.y + 0.5) / at.height - 12,
                          child: Icon(
                            Icons.my_location,
                            color: marker,
                            size: 24,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const Text(
            'روی محل ضبط بزن. برای اختلاف، یک نقطه از نسخهٔ دیگر نگه دار.',
          ),
          TextButton(
            onPressed: () => setState(() => desk.pinned = at),
            child: const Text('نگه‌داشتن این نقطه'),
          ),
          if (pinned != null) Text('نقطهٔ مرجع · ${position(pinned)}'),
          DropdownButton<ReadingLayer>(
            isExpanded: true,
            value: layer,
            items: [
              for (final l in ReadingLayer.values)
                DropdownMenuItem(value: l, child: Text(l.label)),
            ],
            onChanged: (v) => setState(() => layer = v!),
          ),
          TextField(
            controller: note,
            decoration: const InputDecoration(
              labelText: 'ضبط یا توضیح و نام مصحح',
            ),
            maxLength: 8192,
          ),
          FilledButton(
            onPressed: () {
              try {
                desk.record(
                  at,
                  layer,
                  note.text,
                  other: layer == ReadingLayer.variant ? pinned : null,
                );
                setState(note.clear);
              } on FormatException {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('توضیح و نسخهٔ دوم برای اختلاف را بررسی کن.'),
                  ),
                );
              }
            },
            child: const Text('ثبت در دفتر محلی'),
          ),
          for (final r in desk.rows)
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text(r.text),
                    subtitle: Text(r.layer.label),
                    onTap: () => go(r.at),
                    trailing: IconButton(
                      tooltip: 'حذف ضبط',
                      onPressed: () {
                        setState(() => desk.remove(r));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: const Text('ضبط برداشته شد.'),
                            action: SnackBarAction(
                              label: 'برگردان',
                              onPressed: () {
                                desk.record(
                                  r.at,
                                  r.layer,
                                  r.text,
                                  other: r.other,
                                );
                                if (mounted) setState(() {});
                              },
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
                  if (r.other case final o?)
                    TextButton(
                      onPressed: () => go(o),
                      child: Text('نسخهٔ دیگر · ${position(o)}'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
