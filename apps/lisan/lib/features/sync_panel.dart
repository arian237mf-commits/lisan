import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';
import 'package:local_store/local_store.dart';
import '../adapters/sync_http.dart';

class SyncPanel extends StatefulWidget {
  const SyncPanel(this.log, this.endpoint, {super.key});
  final LocalLog log;
  final String endpoint;
  @override
  State<SyncPanel> createState() => _SyncPanelState();
}

class _SyncPanelState extends State<SyncPanel> {
  bool active = false, busy = false;
  final fields = List.generate(5, (_) => TextEditingController());
  String? status;
  SyncView? view;
  DateTime? retryAt;
  @override
  void dispose() {
    for (final f in fields) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function(Sync) operation) async {
    if (!active || busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final c = Sync(
        widget.log,
        fields[0].text,
        fields[1].text,
        origin: widget.endpoint,
      )..enabled = true;
      await operation(c);
      status ??= 'تغییر در صف محلی است. هنوز ارسال نشده است.';
    } on SyncDenied {
      fields[2].clear();
      status = 'دسترسی رد شد. شناسه‌ها و مجوز فعلی را بررسی کن.';
    } on SyncRateLimit catch (e) {
      retryAt = DateTime.now().add(Duration(seconds: e.seconds));
      status = 'تا ${e.seconds} ثانیه دیگر صبر کن.';
    } on LogConflict {
      status = 'تغییر هم‌زمان یا شناسهٔ حذف‌شده. نسخهٔ تازه را دریافت کن.';
    } catch (_) {
      status =
          'انجام نشد. ورودی، مجوز و اتصال را بررسی کن. صف محلی را دوباره بررسی کن.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send(Sync sync) async {
    if (retryAt?.isAfter(DateTime.now()) == true) {
      status = 'هنوز زمان تلاش بعدی نرسیده است.';
      return;
    }
    final exchange = syncHttp(Uri.parse(widget.endpoint), fields[2].text);
    var data = await sync.exchange(exchange);
    if (!mounted) return;
    if (data.reset) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('دستگاه قدیمی است'),
          content: SingleChildScrollView(
            child: Text(
              'نسخهٔ تازه جایگزین نمای همگام دستگاه می‌شود. حذف‌ها بر ویرایش معوق مقدم‌اند. صف باقی‌مانده با ارسال بعدی ادغام می‌شود.\n${data.keys.map((k) => "$k · ${data.values(k).join(' / ')}").join('\n')}',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لغو'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('پذیرش نسخه'),
            ),
          ],
        ),
      );
      if (ok != true) {
        status = 'نسخهٔ محلی تغییر نکرد.';
        return;
      }
      data = await sync.exchange(exchange, acceptReset: true);
    }
    view = data;
    status = data.reset
        ? 'نسخه دریافت شد. صف باقی‌مانده را جداگانه ارسال کن.'
        : 'نسخهٔ ${data.cursor} دریافت شد.';
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('همگام‌سازی انتخابی'),
    children: [
      Text('مقصد سرور · ${widget.endpoint}'),
      SwitchListTile(
        title: const Text('فعال در این صفحه'),
        value: active,
        onChanged: busy
            ? null
            : (v) => setState(() {
                active = v;
                if (!v) {
                  view = null;
                  status = null;
                  for (final f in fields) {
                    f.clear();
                  }
                }
              }),
      ),
      if (active) ...[
        const Text(
          'فقط یادداشت‌های همین فرم، زمان منتخب و خلاصهٔ تمرین‌های انتخابی در صف قرار می‌گیرند. کتاب، صوت یا کلید را در یادداشت ننویس. خروج از صفحه ارسال خودکار ندارد.',
        ),
        for (final (i, label) in [
          'مالک',
          'دستگاه',
          'مجوز موقت دستگاه',
          'شناسهٔ یادداشت',
          'یادداشت قابل ارسال',
        ].indexed)
          TextField(
            controller: fields[i],
            obscureText: i == 2,
            enableSuggestions: i != 2,
            autocorrect: false,
            enabled: !busy,
            onChanged: i < 2 ? (_) => setState(() => view = null) : null,
            decoration: InputDecoration(labelText: label),
          ),
        Wrap(
          children: [
            TextButton(
              onPressed: busy
                  ? null
                  : () => run((c) => c.note(fields[3].text, fields[4].text)),
              child: const Text('افزودن به صف محلی'),
            ),
            for (final duration in ['15', '60'])
              TextButton(
                onPressed: busy
                    ? null
                    : () => run((c) => c.setting('minutes', duration)),
                child: Text('صف · $duration دقیقه'),
              ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => run((c) async {
                      final rows = (await widget.log.history())
                          .where(
                            (e) =>
                                e.kind == ActionKind.attempt &&
                                e.item != null &&
                                e.result != null,
                          )
                          .toList();
                      if (!context.mounted) return;
                      final chosen = await showDialog<StudyEvent>(
                        context: context,
                        builder: (ctx) => SimpleDialog(
                          title: Text(
                            rows.isEmpty
                                ? 'تلاشی ثبت نشده است.'
                                : 'انتخاب خلاصه برای صف',
                          ),
                          children: [
                            for (final e in rows)
                              SimpleDialogOption(
                                onPressed: () => Navigator.pop(ctx, e),
                                child: Text(
                                  '${e.id} · ${e.item!.id} · ${e.sequence} · ${e.result!.name} · کمک ${e.help}',
                                ),
                              ),
                          ],
                        ),
                      );
                      if (chosen == null) {
                        status = 'چیزی به صف افزوده نشد.';
                        return;
                      }
                      final turn =
                          int.tryParse(chosen.session.split(':').last) ?? 0;
                      await c.review(chosen, turn: turn);
                    }),
              child: const Text('انتخاب خلاصهٔ تمرین'),
            ),
            FilledButton(
              onPressed: busy ? null : () => run(send),
              child: const Text('ارسال صف و دریافت'),
            ),
          ],
        ),
        if (status != null) Text(status!),
        if (view case final v?) ...[
          if (v.clockWarning)
            const Text('اختلاف ساعت دستگاه و سرور بیشتر از پنج دقیقه است.'),
          Text(
            '${v.reviews.length} تلاش · ${v.schedule.length} نوبت مستقل در نمای همگام',
          ),
          for (final k in v.keys)
            ListTile(
              title: Text(
                '$k ${v.conflicts.contains(k) ? "· تعارض، یکی را دوباره ثبت کن" : ""}',
              ),
              subtitle: Text(v.values(k).join('\n')),
              trailing: IconButton(
                tooltip: 'قرار دادن حذف در صف',
                icon: const Icon(Icons.delete_outline),
                onPressed: busy
                    ? null
                    : () => run((c) async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text('حذف $k از همهٔ نسخه‌های همگام؟'),
                            content: const Text(
                              'شناسهٔ حذف‌شده قابل استفادهٔ دوباره نیست. تمرین اصلی محلی دست‌نخورده می‌ماند.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('لغو'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('حذف در ارسال بعدی'),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          await c.erase(k);
                          view = null;
                        } else {
                          status = 'حذف لغو شد.';
                        }
                      }),
              ),
            ),
        ],
      ],
    ],
  );
}
