import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';
import 'history.dart';
import 'reader.dart';
import 'contrasts.dart';
import 'manuscript.dart';
import 'package:local_store/local_store.dart';

enum _File { book, history, notes, workshop }

class LibraryView extends StatefulWidget {
  const LibraryView({super.key});
  @override
  State<LibraryView> createState() => _LibraryState();
}

class _LibraryState extends State<LibraryView> {
  final books = <String, LocalBook>{};
  final names = <String, String>{};
  int bytes = 0;
  bool busy = false;
  String? error;
  ReadingDesk desk = ReadingDesk();
  final collation = Collation();
  Future<void> manuscript(LocalBook book, [FolioPoint? initial]) async {
    if (!collation.permitted(book)) {
      var evidence = '';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('مجوز شخصی تصویر'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(names[book.edition]!),
                const Text(
                  'فقط در صورت داشتن حق نمایش، رونویسی و نگهداری خصوصی وارد شو. مبنای اجازه را برای این ویرایش ثبت کن. این اقرار تأیید مستقل مجوز انتشار نیست.',
                ),
                TextField(
                  maxLength: 512,
                  onChanged: (s) => evidence = s,
                  decoration: const InputDecoration(
                    labelText: 'مرجع اجازه یا مالکیت شخصی',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لغو'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('اجازه دارم'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      if (evidence.trim().isEmpty) {
        setState(
          () => error = 'بدون ثبت مبنای اجازه نمی‌توان نسخه را بررسی کرد.',
        );
        return;
      }
      collation.permit(book, evidence);
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManuscriptView(book, collation, initial: initial),
      ),
    );
    if (mounted) {
      setState(() {
        notice = null;
        error = null;
      });
    }
  }

  String? notice;
  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final bytes = utf8.encode(
        jsonEncode({...desk.toJson(), 'collation': collation.export()}),
      );
      if (bytes.length > 16 * 1024 * 1024) throw const FormatException();
      final out = await FilePicker.saveFile(
        fileName: 'lisan-notes-${DateTime.now().millisecondsSinceEpoch}.json',
        bytes: bytes,
        mimeType: 'application/json',
      );
      if (out != null) {
        notice = 'درخواست ذخیره انجام شد. فایل را پیش از خروج بررسی کن.';
      }
    } catch (_) {
      error = 'ذخیره انجام نشد. فضای آزاد و سقف ۱۶ مگابایت را بررسی کن.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open(_File type) async {
    final limit = switch (type) {
      _File.history || _File.workshop => 2,
      _File.notes => 16,
      _File.book => 64,
    };
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      final file = files.single;
      final size = await file.length();
      if (size == null ||
          size <= 0 ||
          size > limit * 1024 * 1024 ||
          (type == _File.book && bytes + size > 128 * 1024 * 1024)) {
        throw const FormatException();
      }
      final buffer = await file.readAsBytes();
      if (buffer.length != size) throw const FormatException();
      final data = jsonDecode(utf8.decode(buffer)) as Map;
      if (type == _File.notes) {
        final imported = ReadingDesk.read(data, books);
        final manuscriptRows = (data['collation'] ?? []) as List;

        if (!mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              'افزودن ${digits(imported.marks.length + manuscriptRows.length)} حاشیه به دفتر؟',
            ),
            content: const Text('یادداشت‌های تکراری نیز افزوده می‌شوند.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('لغو'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('افزودن'),
              ),
            ],
          ),
        );
        if (ok == true) {
          collation.import(manuscriptRows, books);
          for (final mark in imported.marks) {
            desk.add(mark);
          }
        }
      } else if (type == _File.workshop) {
        final dataSet = WorkshopSources.read(data, books);
        if (mounted) {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ContrastView(dataSet)),
          );
        }
      } else if (type == _File.history) {
        final t = Timeline.fromJson(data, books);
        if (mounted) {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => HistoryView(t)),
          );
        }
      } else {
        final book = LocalBook.fromJson(data);
        if (books.containsKey(book.edition)) throw const FormatException();
        books[book.edition] = book;
        names[book.edition] = file.name;
        bytes += size;
      }
    } catch (_) {
      error =
          'پرونده باز نشد. اندازه، نسخه، مجوز تصویر، تکراری نبودن کتاب و نشانی شاهدها را بررسی کن.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('کتابخانهٔ شخصی')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'کتاب آماده‌شده با ابزار محلی را باز کن. این فایل‌ها ارسال نمی‌شوند و با خروج از کتابخانه از این فهرست کنار می‌روند.',
        ),
        FilledButton.icon(
          icon: const Icon(Icons.folder_open),
          onPressed: busy ? null : () => open(_File.book),
          label: const Text('باز کردن فایل ‎.book'),
        ),
        if (error != null)
          Text(
            error!,
            semanticsLabel: error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        for (final b in books.values) ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.menu_book),
                  label: Text(names[b.edition]!),
                  onPressed: busy
                      ? null
                      : () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ReaderView(b, desk),
                            ),
                          );
                          if (mounted) setState(() => notice = null);
                        },
                ),
              ),
              if (b.pages.any((p) => p.image.isNotEmpty))
                IconButton(
                  tooltip: 'بررسی نسخهٔ خطی',
                  onPressed: busy ? null : () => manuscript(b),
                  icon: const Icon(Icons.image_search),
                ),
            ],
          ),
          SelectableText(b.edition, textDirection: TextDirection.ltr),
        ],
        if (books.isNotEmpty) ...[
          const Divider(),
          const Text(
            'دفتر این جلسه در حافظه است. برای ورود ضبط‌ها، ابتدا مجوز هر تصویر را در بررسی نسخهٔ خطی ثبت کن. پیش از خروج، فایل شخصی و بدون رمزگذاری یادداشت‌ها و نقل‌ها را ذخیره کن.',
          ),
          if (notice != null) Text(notice!),
          Wrap(
            children: [
              TextButton(
                onPressed: busy ? null : () => open(_File.notes),
                child: const Text('ورود دفتر'),
              ),
              TextButton(
                onPressed:
                    busy || (desk.marks.isEmpty && collation.rows.isEmpty)
                    ? null
                    : save,
                child: const Text('صدور یادداشت و ارجاع'),
              ),
            ],
          ),
          ExpansionTile(
            title: Text(
              'دفتر · ${digits(desk.marks.length + collation.rows.length)}',
            ),
            children: [
              for (final r in collation.rows)
                ListTile(
                  title: Text(r.text),
                  subtitle: Text(r.layer.label),
                  onTap: () => manuscript(r.at.book, r.at),
                ),
              for (final m in desk.marks)
                ListTile(
                  title: Text('${m.kind.label} · ${m.text}'),
                  subtitle: Text(
                    '${m.ref.quote} · صفحهٔ ${digits(m.ref.page)}',
                  ),
                  onTap: () => showPage(context, m.ref),
                ),
            ],
          ),
        ],
        const Divider(),
        const Text(
          'برای مقایسهٔ واژه‌ها، کتاب‌های منبع را باز کن و سپس پروندهٔ خط زمان را انتخاب کن.',
        ),
        OutlinedButton(
          onPressed: busy || books.isEmpty ? null : () => open(_File.history),
          child: const Text('خط زمان واژه از پروندهٔ JSON'),
        ),
        OutlinedButton(
          onPressed: busy || books.isEmpty ? null : () => open(_File.workshop),
          child: const Text('شواهد صرف و بلاغت از پروندهٔ JSON'),
        ),
      ],
    ),
  );
}
