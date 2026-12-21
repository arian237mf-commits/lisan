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
    final total = p.lessons.length;
    final row = p.current.toJson();
    final dayLabel = row['day'] == 1 ? 'روز اول' : 'روز دوم';
    final started =
        p.state['started'] == true ||
        p.state['pausedScreen'] != null ||
        p.state['action'] == 'pause' ||
        p.results.isNotEmpty ||
        p.reviewing;
    final seconds = p.elapsed ~/ 1000;
    final date = p.nextDue?.toLocal();
    final nextTime = date?.toString().split('.').first;
    final last = p.results.length == total;
    Widget primary(String label, String action) =>
        FilledButton(onPressed: () => send(action), child: Text(label));
    Widget card(List<Widget> children) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Theme.of(context).colorScheme.secondaryContainer,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          'نمونهٔ توسعه · تمرین دیداری \u2066L0.1 (${p.index + 1}/$total)\u2069',
          style: text.titleMedium,
        ),
        if (!p.active && !p.completed) ...[
          const Text('سطح مبتدی · فقط تمرین خط از روزهای اول و دوم'),
          Text('${m[0]} گفتار · ${m[1]} قرآن · ${m[2]} ساختار · ${m[3]} مرور'),
        ],
        if (p.active || p.completed || started)
          Text(
            'زمان واقعی ${p.reviewing ? "مرور" : "تمرین"}  ${fa(seconds ~/ 60)} دقیقه و ${fa(seconds % 60)} ثانیه  ·  بودجهٔ روز ${fa(p.budget.current.minutes)} دقیقه',
          ),
        if (p.active && !p.reviewing) ...[
          LinearProgressIndicator(
            value: p.results.length / total,
            semanticsLabel: 'پاسخ‌های ثبت‌شده',
          ),
          Text(
            '$dayLabel  ·  ${fa(p.results.length)} از ${fa(total)} فعالیت پاسخ داده شده',
          ),
        ],
        if (p.reviewing) Text('مرور یک فعالیت · $dayLabel'),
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
            Text('پایان جلسه', style: text.headlineSmall),
            Text('${fa(total)} فعالیت دیداری', style: text.titleMedium),
            Text('درست و مستقل  ${fa(p.count("independent"))}'),
            Text('درست با کمک  ${fa(p.count("assisted"))}'),
            Text('ناموفق  ${fa(p.count("failed"))}'),
            Text('سنجیده‌نشده  ${fa(p.count("unknown"))}'),
          ]),
          const Text(
            'هر فعالیت یک بار شمرده می‌شود. کمک و تکرار شاهد تازهٔ تسلط نیست. این تمرین شنیدن و تلفظ را نمی‌سنجد.',
          ),
          button('بازبینی تمرین‌ها', 'revisit'),
        ] else if (!p.active) ...[
          if (!started)
            card([
              Text('اول ببین · $dayLabel', style: text.titleMedium),
              SelectableText(row['teach'], style: text.titleLarge),
              if (row['preview'] != null) Text(row['preview']),
            ]),
          primary(started ? 'ادامه' : 'شروع درس', 'start'),
          if (!p.reviewing) button('سنجش اختیاری', 'check'),
        ] else if (p.state['screen'] == 'teach') ...[
          card([
            Text('آشنایی با نشانه · $dayLabel', style: text.titleMedium),
            Text(row['teach'], style: text.titleLarge),
          ]),
          primary('آماده‌ام', 'ready'),
          button('مکث', 'pause'),
        ] else ...[
          Text(p.current.instruction, style: text.titleLarge),
          if (p.state['explain'] == true) Text(row['teach']),
          if (p.state['hint'] == true)
            Text(p.current.hint, style: text.bodyLarge),
          for (final c in p.key.options.entries)
            OutlinedButton(
              onPressed: () => send('answer', choice: c.key),
              style: OutlinedButton.styleFrom(
                backgroundColor: answer == c.key
                    ? Theme.of(context).colorScheme.primaryContainer
                    : null,
                minimumSize: const Size(48, 64),
              ),
              child: Text(c.value, style: text.headlineMedium),
            ),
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
            if (p.reviewing)
              primary('پایان مرور', 'finish')
            else if (last)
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
              if (!p.reviewing) button('تعویض تمرین', 'switch'),
              button('مکث', 'pause'),
            ],
          ),
        ],
        if (!p.reviewing && p.state['screen'] != 'check')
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
        const Divider(),
      ],
    );
  }
}
