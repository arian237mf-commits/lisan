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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text('مبتدی · گفتار بغدادی و روخوانی از پایه', style: text.titleMedium),
        Text(
          'زمان باقی‌مانده: ${fa(p.remaining)} دقیقه · شناخت حرف، نخستین گام روخوانی است.',
        ),
        Text('${m[0]} گفتار · ${m[1]} قرآن · ${m[2]} ساختار · ${m[3]} مرور'),
        const Text('فعلاً فقط تمرین خط آماده است.'),
        if (p.dueIndex != null) button('مرور سررسید', 'review'),
        if (p.state['screen'] == 'check') ...[
          const Text('خودسنجی بدون نمره · صدای تأییدشده در دسترس نیست.'),
          Text(prompts[p.state['step']], style: text.titleLarge),
          button(choices[p.state['step']][0], 'selfYes'),
          button(choices[p.state['step']][1], 'selfNo'),
          button('نمی‌دانم', 'unknown'),
          if (p.state['step'] == 1) button('نمی‌توانم ضبط کنم', 'noMic'),
          button('پایان سنجش', 'stop'),
        ] else if (!p.active) ...[
          FilledButton(
            onPressed: () => send('start'),
            child: Text(
              p.state.containsKey('index') ||
                      p.state['answer'] != null ||
                      p.state['hint'] == true ||
                      p.state['action'] == 'pause'
                  ? 'ادامه'
                  : 'شروع درس',
            ),
          ),
          button('سنجش اختیاری', 'check'),
        ] else ...[
          Text(p.current.instruction, style: text.titleMedium),
          if (p.state['hint'] == true)
            Text(p.current.hint, style: text.bodyLarge),
          for (final c in p.key.options.entries)
            OutlinedButton(
              onPressed: () => send('answer', choice: c.key),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 64)),
              child: Text(c.value, style: text.headlineMedium),
            ),
          if (answer != null)
            Semantics(
              liveRegion: true,
              child: Text(
                answer == '?'
                    ? 'اشکالی ندارد. به نمونه نگاه کن و دوباره تلاش کن.'
                    : p.key.feedback[answer]!,
                style: text.titleMedium,
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              button('راهنما', 'hint'),
              button('نمی‌دانم', 'answer', choice: '?'),
              button('تعویض تمرین', 'switch'),
              button('مکث', 'pause'),
            ],
          ),
        ],
      ],
    );
  }
}
