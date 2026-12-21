import 'package:learning_core/learning_core.dart';
import 'package:flutter/material.dart';
import '../app/practice.dart';

class PracticeView extends StatelessWidget {
  const PracticeView(this.practice, this.send, {super.key});
  final Practice practice;
  final void Function(String, {String? choice}) send;
  @override
  Widget build(BuildContext context) {
    final p = practice;
    final text = Theme.of(context).textTheme;
    final day = DayPlan(p.budget.current);
    String fa(int n) =>
        n.toString().split('').map((c) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(c)]).join();
    final m = day.minutes.map(fa).toList();
    final answer = p.state['answer'];
    Widget button(String label, String action, {String? choice}) =>
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52)),
          onPressed: () => send(action, choice: choice),
          child: Text(label),
        );
    const prompts = [
      'در «ب» نقطه کجاست؟',
      '«بَ» را برای خودت بخوان. توانستی؟ ضبط صدا لازم نیست.',
      'در آغاز دیدار کسی به تو سلام می‌کند. چه می‌کنی؟',
      '«سلام» در شروع دیدار چه معنایی دارد؟',
    ];
    const choices = [
      ['زیر حرف', 'بالای حرف'],
      ['بله', 'هنوز نه'],
      ['پاسخ سلام می‌دهم', 'خداحافظی می‌کنم'],
      ['درود', 'خداحافظی'],
    ];
    final total = p.route.length;
    final row = p.question;
    final dayLabel = 'روز ${fa(p.day)}';
    final started =
        p.state['started'] == true ||
        p.state['pausedScreen'] != null ||
        p.results.isNotEmpty ||
        p.reviewing;
    final seconds = p.dayMs ~/ 1000;
    final date = p.nextDue?.toLocal();
    final nextTime = date?.toString().split('.').first;
    final color = Theme.of(context).colorScheme;
    Widget primary(String label, String action) =>
        FilledButton(onPressed: () => send(action), child: Text(label));
    Widget card(List<Widget> children) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: color.secondaryContainer,
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: children,
        ),
      ),
    );
    Widget board() => Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final d in p.days)
          Semantics(
            label: 'روز ${fa(d)}، ${p.topic(d)}',
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 11),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: d == p.day
                    ? color.primary
                    : color.surfaceContainerHighest,
              ),
              child: Text(
                p.group(d).every((i) => p.results.containsKey(p.lessons[i].id))
                    ? '✓ ${fa(d)}'
                    : fa(d),
                style: text.titleMedium?.copyWith(
                  color: d == p.day ? color.onPrimary : color.onSurface,
                ),
              ),
            ),
          ),
      ],
    );
    Widget options() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final c in p.key.options.entries)
          OutlinedButton(
            onPressed: () => send('answer', choice: c.key),
            style: OutlinedButton.styleFrom(
              backgroundColor: answer == c.key ? color.primaryContainer : null,
              minimumSize: const Size(48, 62),
            ),
            child: Text(
              c.value,
              style: c.value.length > 12
                  ? text.titleLarge
                  : text.headlineMedium,
            ),
          ),
      ],
    );
    Widget assembly() => card([
      Text('قطعه‌ها را به ترتیب از راست انتخاب کن.', style: text.titleMedium),
      Center(
        child: Text(
          p.piece ?? p.key.options[answer] ?? '…',
          style: text.headlineLarge,
        ),
      ),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 14,
        children: [
          for (final tile in p.pieces)
            OutlinedButton(
              onPressed: p.piece == tile
                  ? null
                  : () => send('piece', choice: tile),
              style: OutlinedButton.styleFrom(minimumSize: const Size(80, 62)),
              child: Text(tile, style: text.headlineMedium),
            ),
        ],
      ),
      if (p.piece != null) button('پاک کردن قطعه', 'resetBuild'),
    ]);
    final details = p.state['detail']?[p.current.id];
    final independence = p.recovering
        ? 'این بازآزمایی نمرهٔ تسلط را تغییر نمی‌دهد.'
        : 'این تمرین شنیدن و تلفظ را نمی‌سنجد.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          'نمونهٔ توسعه · تمرین دیداری \u2066L0.1 (${p.day}/${p.days.length})\u2069',
          style: text.titleMedium,
        ),
        if (!p.active && !p.completed) ...[
          const Text('سطح مبتدی · فقط تمرین خط'),
          Text('${m[0]} گفتار · ${m[1]} قرآن · ${m[2]} ساختار · ${m[3]} مرور'),
        ],
        if (!p.reviewing && !p.active) ...[
          board(),
          Text(
            '${fa(p.due.length)} مرور سررسیده  ·  ${fa(p.recovery.length)} تمرین جبرانی آماده',
          ),
        ],
        if (p.active || p.completed || started)
          Text(
            'زمان واقعی ${p.recovering
                ? "تمرین جبرانی"
                : p.reviewing
                ? "مرور"
                : "تمرین"}  ${fa(seconds ~/ 60)} دقیقه و ${fa(seconds % 60)} ثانیه  ·  بودجهٔ روز ${fa(p.budget.current.minutes)} دقیقه',
          ),
        if (p.active && !p.reviewing) ...[
          LinearProgressIndicator(
            value: p.answered / total,
            semanticsLabel: 'پاسخ‌های ثبت‌شده',
          ),
          Text(
            '$dayLabel · ${p.topic(p.day)}  ·  ${fa(p.answered)} از ${fa(total)} پاسخ',
          ),
        ],
        if (p.reviewing)
          Text(
            p.recovering
                ? 'تمرین جبرانی · نمونهٔ تازه · $dayLabel'
                : 'مرور یک فعالیت · $dayLabel',
            style: text.titleMedium,
          ),
        if (p.state['screen'] == 'check') ...[
          const Text('خودسنجی بدون نمره · صدای تأییدشده در دسترس نیست.'),
          Text(prompts[p.state['step']], style: text.titleLarge),
          button(choices[p.state['step']][0], 'selfYes'),
          button(choices[p.state['step']][1], 'selfNo'),
          button('نمی‌دانم', 'unknown'),
          if (p.state['step'] == 1) button('نمی‌توانم ضبط کنم', 'noMic'),
          button('پایان سنجش', 'stop'),
        ] else if (p.completed) ...[
          card([
            Text(
              p.legacy ? 'پایان جلسه' : 'پایان $dayLabel',
              style: text.headlineSmall,
            ),
            Text('${fa(total)} فعالیت دیداری', style: text.titleMedium),
            Text('درست و مستقل  ${fa(p.count("independent"))}'),
            Text('درست با کمک درخواستی  ${fa(p.count("assisted"))}'),
            Text('درست در تمرین مرتبط  ${fa(p.count("related"))}'),
            Text('درست پس از اصلاح  ${fa(p.count("corrected"))}'),
            Text('ناموفق  ${fa(p.count("failed"))}'),
            Text('سنجیده‌نشده  ${fa(p.count("unknown"))}'),
          ]),
          Text('نکتهٔ بازآموزی · ${p.tip}'),
          if (p.nextDay != null) ...[
            Text('بدون انتظار می‌توانی سراغ «${p.topic(p.nextDay!)}» بروی.'),
            primary('ادامهٔ مسیر', 'advance'),
          ] else
            const Text(
              'مسیر دیداری تمام شد. برای سنجش رسمی شواهد کافی نداریم.',
            ),
          ExpansionTile(
            title: const Text('جزئیات تلاش‌ها و امتیاز'),
            children: [
              for (final i in p.route) ListTile(title: Text(p.report(i))),
              const Text(
                'فقط اولین تلاش مستقل هر خانواده در این جلسه وارد محاسبه می‌شود. راهنما، توضیح، تکرار و بازخورد تازه امتیاز مستقل ندارند.',
              ),
            ],
          ),
          Text(independence),
          button('بازبینی تمرین‌ها', 'revisit'),
        ] else if (!p.active) ...[
          if (!started)
            card([
              Text('$dayLabel · ${p.topic(p.day)}', style: text.titleMedium),
              SelectableText(row['teach'], style: text.titleLarge),
              Text('نمونهٔ حل‌شده · ${row["example"]}'),
              if (row['preview'] != null) Text(row['preview']),
            ]),
          Text(
            started
                ? 'ادامه از آخرین گام ذخیره‌شده · ${row["goal"]}'
                : 'پیشنهاد امروز · اول نقطه و حرکت را از هم تشخیص بده تا خواندن ترکیب‌ها آسان‌تر شود.',
          ),
          primary(started ? 'ادامه' : 'شروع درس', 'start'),
          if (!p.reviewing) button('سنجش اختیاری', 'check'),
        ] else if (p.state['screen'] == 'teach') ...[
          card([
            Text('آشنایی با نشانه · $dayLabel', style: text.titleMedium),
            Text(row['teach'], style: text.titleLarge),
            Text('نمونهٔ حل‌شده · ${row["example"]}', style: text.bodyLarge),
          ]),
          primary('آماده‌ام', 'ready'),
          button('مکث', 'pause'),
        ] else ...[
          if (row['interaction'] == 'error')
            Text('خطا را پیدا کن', style: text.titleMedium),
          Text(p.current.instruction, style: text.titleLarge),
          if (p.state['explain'] == true)
            Text('${row["teach"]}\n${row["example"]}'),
          if (p.state['hint'] == true)
            Text(p.current.hint, style: text.bodyLarge),
          if (row['interaction'] == 'build') assembly() else options(),
          if (answer != null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                answer == '?'
                    ? 'این مورد سنجیده نشد. توضیح را ببین یا به تمرین بعد برو.'
                    : p.key.feedback[answer]!,
                style: text.titleMedium,
              ),
            ),
            if (p.recovering)
              Text(
                details?['reason'] == 'independent' &&
                        details?['first'] == 'pass'
                    ? 'در بازآزمایی مستقل درست بود. این هدف از صف جبرانی خارج شد.'
                    : 'هنوز برای این هدف به تمرین تازه نیاز داری.',
              ),
            if (p.reviewing)
              primary(
                p.recovering ? 'پایان تمرین جبرانی' : 'پایان مرور',
                'finish',
              )
            else if (p.dayDone)
              primary('پایان جلسه', 'finish')
            else
              primary('بعدی', 'next'),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              button('راهنما', 'hint'),
              button('توضیح', 'explain'),
              button('نمی‌دانم', 'answer', choice: '?'),
              if (!p.reviewing && p.destination(switching: true) != null)
                button('تعویض تمرین', 'switch'),
              button('مکث', 'pause'),
            ],
          ),
          if (p.recovering) Text(independence),
        ],
        if (!p.reviewing && p.state['screen'] != 'check') ...[
          if (p.hasRecovery) ...[
            Text(
              'برای ${fa(p.recovery.length)} هدفِ بدون موعد مستقل نمونهٔ تازه آماده است.',
            ),
            button('تمرین جبرانی', 'recover'),
          ] else if (!p.active && p.nextRecovery != null)
            Text(
              'تمرین جبرانی بعدی  \u2066${p.nextRecovery!.toLocal().toString().split(".").first}\u2069',
            ),
          if (p.dueIndex != null) ...[
            Text(
              '${fa(p.due.length)} مرور سررسید شده · پاسخ کمکی موعد را عقب نمی‌اندازد.',
            ),
            button('مرور سررسید', 'review'),
          ] else if (!p.active)
            Text(
              nextTime == null
                  ? 'هنوز پاسخی مستقل برای زمان‌بندی مرور ثبت نشده است.'
                  : 'فعلاً مروری سررسید نشده است. نزدیک‌ترین مرور به وقت محلی  \u2066$nextTime\u2069',
            ),
        ],
        const Divider(),
      ],
    );
  }
}
