import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:local_store/local_store.dart';

class TransferPanel extends StatefulWidget {
  const TransferPanel(this.store, this.reload, {super.key});
  final LocalLog store;
  final Future<void> Function() reload;
  @override
  State<TransferPanel> createState() => _TransferPanelState();
}

class _TransferPanelState extends State<TransferPanel> {
  bool audio = false, busy = false;
  String message = '';
  Future<bool> requestSave(Uint8List bytes, String name) async {
    final uri = await FilePicker.saveFile(
      fileName: 'lisan-$name-${DateTime.now().millisecondsSinceEpoch}.zip',
      bytes: bytes,
      mimeType: 'application/zip',
    );
    // file_picker_web 4.4 returns null after requesting a browser download.
    // Require the user's separate confirmation of the rollback file below.
    return kIsWeb || uri != null;
  }

  Future<bool> confirm(String text, String action) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            content: Text(text),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('لغو'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> run(bool importing) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      if (!importing) {
        final data = await widget.store.snapshot();
        if (await requestSave(data.encode(includeAudio: audio), 'export')) {
          message = 'درخواست ذخیره انجام شد. فایل را بررسی کن.';
        }
        return;
      }
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (files.isEmpty) return;
      final file = files.single;
      if ((await file.length() ?? Transfer.limit + 1) > Transfer.limit) {
        throw const FormatException();
      }
      final preview = await Restore.preview(
        widget.store,
        await file.readAsBytes(),
      );
      if (!await confirm(
        'با جایگزینی، ${preview.removed} رخداد حذف می‌شود و ${preview.conflicts} رخداد تعارض دارد. یادداشت‌ها، تنظیمات و صوت هم جایگزین می‌شوند. ابتدا یک پشتیبان محلی شامل صوت ذخیره کن.',
        'ذخیرهٔ پشتیبان',
      )) {
        return;
      }
      if (!await requestSave(preview.backup, 'rollback')) return;
      if (!await confirm(
        'پیش از ادامه، ذخیره شدن فایل پشتیبان را بررسی کن. اگر ذخیره نشد، لغو کن. آیا پشتیبان را داری و می‌خواهی همهٔ داده‌های یادگیری با فایل انتخابی جایگزین شوند؟',
        'جایگزینی',
      )) {
        return;
      }
      await preview.apply();
      await widget.reload();
      message = 'بازیابی انجام شد.';
    } catch (_) {
      message =
          'انتقال انجام نشد. نسخه، سلامت و اندازهٔ فایل و فضای آزاد را بررسی کن.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('انتقال و بازیابی'),
    children: [
      const Text(
        'فایل شخصی و بدون رمزگذاری است. حداکثر ۳۲ مگابایت. فقط از پشتیبان مطمئن استفاده کن.',
      ),
      CheckboxListTile(
        title: const Text('افزودن صوت شخصی به خروجی'),
        value: audio,
        onChanged: busy ? null : (v) => setState(() => audio = v!),
      ),
      Wrap(
        children: [
          TextButton(
            onPressed: busy ? null : () => run(false),
            child: const Text('خروجی ZIP'),
          ),
          TextButton(
            onPressed: busy ? null : () => run(true),
            child: const Text('بررسی پشتیبان'),
          ),
        ],
      ),
      if (message.isNotEmpty) Semantics(liveRegion: true, child: Text(message)),
    ],
  );
}
