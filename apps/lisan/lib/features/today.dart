import 'sync_panel.dart';
import 'library.dart';
import 'lexicon.dart';
import 'workshop.dart';
import 'voice.dart';
import 'package:local_store/local_store.dart';
import 'transfer.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:learning_core/learning_core.dart';

import '../app/practice.dart';
import 'practice_view.dart';

class Today extends StatefulWidget {
  const Today({
    super.key,
    required this.budget,
    required this.store,
    required this.now,
  });
  final DateTime Function() now;
  final AttemptLog? store;
  final TimeBudget budget;
  @override
  State<Today> createState() => _TodayState();
}

class _TodayState extends State<Today> with WidgetsBindingObserver {
  Timer? ticker;
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker?.cancel();
    practice?.timer.stop();
    super.dispose();
  }

  bool foreground = true, covered = false, refreshing = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed;
    final wasRunning = practice?.timer.isRunning == true;
    foreground = visible;
    practice?.visible(visible && !covered);
    if (visible) {
      updateDue();
    } else if (wasRunning) {
      send('checkpoint');
    }
  }

  Future<void> updateDue() async {
    final p = practice;
    if (p == null || refreshing || busy) return;
    refreshing = true;
    try {
      await p.refresh();
    } catch (_) {
      error = 'زمان مرور خوانده نشد. برنامه را دوباره باز کن.';
    } finally {
      refreshing = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> visit(Widget view) async {
    covered = true;
    practice?.visible(false);
    try {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => view));
    } finally {
      covered = false;
      if (mounted) {
        practice?.visible(foreground);
        await updateDue();
      }
    }
  }

  Practice? practice;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final p = practice;
      if (p == null || busy || !foreground || covered) return;
      if (p.nextWake != null && !p.nextWake!.isAfter(widget.now().toUtc())) {
        updateDue();
      }
      if (practice?.active == true) setState(() {});
    });
    load();
  }

  Future<void> load() async {
    if (widget.store == null) {
      error = 'ذخیره‌سازی در دسترس نیست. برنامه را دوباره باز کن.';
      return;
    }
    if (!kDebugMode) return;
    try {
      final p = Practice(widget.store!, widget.budget, widget.now);
      await p.open();
      practice?.visible(false);
      p.visible(mounted && foreground && !covered);
      if (mounted) {
        setState(() {
          practice = p;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'بازیابی درس انجام نشد. داده‌ها را پیش از تلاش دوباره بررسی کن.',
        );
      }
    }
  }

  Future<void> send(String action, {String? choice}) async {
    if (busy || practice == null) return;
    busy = true;
    try {
      if (action == 'review') {
        await practice!.beginReview();
      } else {
        await practice!.save(action, choice: choice);
      }
      error = null;
    } catch (_) {
      error =
          'اقدام ذخیره نشد. فضای آزاد را بررسی کن و دوباره برنامه را باز کن.';
    } finally {
      busy = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final short = widget.budget.current == Budget.short;
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,

                children: [
                  Text(
                    'لسان',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    header: true,
                    child: Text('امروز', style: theme.textTheme.headlineLarge),
                  ),
                  const SizedBox(height: 16),
                  if (practice?.active != true && practice?.completed != true)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              short ? '۱۵ دقیقه' : '۶۰ دقیقه',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                            Text(
                              'برنامهٔ پیشنهادی روزانه',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(height: 20),
                            FilledButton.tonal(
                              onPressed: practice == null
                                  ? () => setState(
                                      () => widget.budget.select(
                                        short ? Budget.normal : Budget.short,
                                      ),
                                    )
                                  : () => send('budget'),
                              child: Text(short ? 'جلسهٔ کامل' : 'جلسهٔ کوتاه'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 28),
                  if (error != null) Text(error!),
                  if (kIsWeb &&
                      practice?.active != true &&
                      practice?.completed != true)
                    const Text(
                      'پیشرفت در همین مرورگر ذخیره می‌شود. پاک کردن داده‌ها آن را حذف می‌کند.',
                    ),
                  if (kDebugMode) ...[
                    if (practice != null) PracticeView(practice!, send),
                    TextButton(
                      onPressed: () => visit(const LexiconView()),
                      child: const Text('گشت واژگان'),
                    ),
                    TextButton(
                      onPressed: () => visit(const WorkshopView()),
                      child: const Text('کارگاه جمله'),
                    ),
                  ] else
                    const Text(
                      'بستهٔ آموزشی تأییدشده نصب نشده است. درس و مرور در دسترس نیست. می‌توانی کتاب شخصی را باز کنی، صدا را بازبشنوی یا پشتیبانت را بررسی کنی.',
                    ),
                  TextButton(
                    onPressed: () => visit(const VoiceLab()),
                    child: const Text('بازشنیدن صدا'),
                  ),
                  TextButton(
                    onPressed: () => visit(const LibraryView()),
                    child: const Text('کتابخانه و تاریخ واژه‌ها'),
                  ),
                  if (widget.store case final LocalLog log)
                    TransferPanel(log, load),
                  if (const String.fromEnvironment('LISAN_SYNC').isNotEmpty)
                    if (widget.store case final LocalLog log)
                      SyncPanel(
                        log,
                        const String.fromEnvironment('LISAN_SYNC'),
                      ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
