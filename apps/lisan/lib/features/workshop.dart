import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';

/// Debug-only demonstration of the construction requested in docs/content.md.
class WorkshopView extends StatefulWidget {
  const WorkshopView({super.key});
  @override
  State<WorkshopView> createState() => _WorkshopViewState();
}

class _WorkshopViewState extends State<WorkshopView> {
  static const ref = 'docs/content.md · آزمایشگاه دستور';
  final verb = VerbTable(
    'فَعَلَ',
    {'m': 'كَتَبَ', 'f': 'كَتَبَتْ'},
    {'m': 'كُتِبَ'},
    ['كِتَاب', 'كَاتِب', 'مَكْتَبَة'],
    'docs/bridges.md · بند ۲',
  );
  final input = TextEditingController();
  bool female = false, passive = false;
  String feedback = '';
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final subject = female
        ? const Noun('الطَّالِبَةُ', 'الطَّالِبَةَ', 'f', 'دانش‌آموز')
        : const Noun('الطَّالِبُ', 'الطَّالِبَ', 'm', 'دانش‌آموز');
    const lesson = Noun('الدَّرْسُ', 'الدَّرْسَ', 'm', 'درس');
    final clause = Clause(
      verb,
      subject,
      lesson,
      ref,
      isPassive: passive,
      translation: passive ? 'درس نوشته شد.' : 'دانش‌آموز درس را نوشت.',
    );
    final lab = Workshop([clause]);
    void change(bool agent) {
      setState(() {
        if (agent) {
          female = !female;
          passive = false;
        } else {
          passive = !passive;
        }
        input.clear();
        feedback = '';
      });
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('کارگاه جمله')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              const Text(
                'پیش‌نویس توسعه · جملهٔ پایه از کیت است. تبدیل و ترجمه هنوز بازبینی نشده‌اند و امتیاز ندارند.',
              ),
              Text(
                clause.words.join(' '),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Wrap(
                spacing: 12,
                children: [
                  OutlinedButton(
                    onPressed: () => change(true),
                    child: const Text('تغییر فاعل'),
                  ),
                  OutlinedButton(
                    onPressed: () => change(false),
                    child: Text(passive ? 'معلوم' : 'مجهول'),
                  ),
                ],
              ),
              Text(
                'وزن پایه: ${verb.pattern} · خانواده: ${verb.derivatives.join("، ")}',
              ),
              for (final (n, part) in clause.tree.indexed)
                Text(
                  '${clause.words[n]}  ${part.parent == null ? "فعل" : "← ${clause.words[part.parent!]}"}\n${part.reason}',
                ),
              TextField(
                controller: input,
                decoration: const InputDecoration(
                  labelText: 'جملهٔ عربی یا ترجمهٔ فارسی',
                  border: OutlineInputBorder(),
                ),
              ),
              FilledButton(
                onPressed: () => setState(() {
                  final words = input.text.trim();
                  final result = lab.translate(words);
                  feedback = result.isEmpty
                      ? 'صورت پیشنهادی: ${clause.words.join(" ")}\n${clause.translation}'
                      : result.join('، ');
                }),
                child: const Text('مقایسه با نمونه'),
              ),
              if (feedback.isNotEmpty) Text(feedback),
            ],
          ),
        ),
      ),
    );
  }
}
