import 'dart:async';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import '../adapters/clip_io.dart'
    if (dart.library.js_interop) '../adapters/clip_web.dart';

/// Mono signed PCM16 at 16 kHz. One millisecond is exactly 32 bytes.
Uint8List wav(Uint8List pcm, int start, int end) {
  if (start < 0 || end <= start || end * 32 > pcm.length) {
    throw RangeError('clip');
  }
  final n = (end - start) * 32;
  final result = Uint8List(44 + n);
  final header = ByteData.sublistView(result);
  void tag(int at, String s) => result.setAll(at, s.codeUnits);
  void u32(int at, int value) => header.setUint32(at, value, Endian.little);
  void u16(int at, int value) => header.setUint16(at, value, Endian.little);
  tag(0, 'RIFF');
  u32(4, n + 36);
  tag(8, 'WAVEfmt ');
  u32(16, 16);
  u16(20, 1);
  u16(22, 1);
  u32(24, 16000);
  u32(28, 32000);
  u16(32, 2);
  u16(34, 16);
  tag(36, 'data');
  u32(40, n);
  result.setRange(44, 44 + n, pcm, 32 * start);
  return result;
}

class Takes {
  final clips = <Uint8List>[];
  BytesBuilder? pending;
  void start() => pending = BytesBuilder();
  static const limit = 32000 * 60;
  void add(Uint8List bytes) {
    final buffer = pending;
    if (buffer == null) return;
    final remaining = limit - buffer.length;
    if (remaining > 0) {
      buffer.add(
        bytes.length <= remaining
            ? bytes
            : Uint8List.sublistView(bytes, 0, remaining),
      );
    }
  }

  void cancel() {
    pending?.clear();
    pending = null;
  }

  bool finish() {
    final bytes = pending?.takeBytes();
    cancel();
    if (bytes == null || bytes.length < 3200) return false;
    if (clips.length == 2) clips.removeLast();
    clips.add(
      bytes.length.isEven
          ? bytes
          : Uint8List.sublistView(bytes, 0, bytes.length - 1),
    );
    return true;
  }

  void clear() {
    cancel();
    clips.clear();
  }
}

class VoiceLab extends StatefulWidget {
  final AudioRecorder Function()? recorder;
  const VoiceLab({super.key, this.recorder});
  @override
  State<VoiceLab> createState() => _VoiceLabState();
}

class _VoiceLabState extends State<VoiceLab> with WidgetsBindingObserver {
  final takes = Takes();
  AudioRecorder? mic;
  AudioPlayer? player;
  StreamSubscription<Uint8List>? stream;
  StreamSubscription<RecordState>? states;
  String status = 'ضبط فقط برای بازشنیدن است. با بستن صفحه پاک می‌شود.';
  bool recording = false, waiting = false, playing = false;
  Future<void>? cleanup;
  bool disposing = false;
  double rate = 1;
  RangeValues range = const RangeValues(0, 1);
  int generation = 0;
  Completer<void>? stop;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.inactive && (playing || recording)) ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      interrupt();
    }
  }

  void report(String msg) {
    if (mounted) setState(() => status = msg);
  }

  Future<void> record() async {
    if (waiting || recording || playing || cleanup != null) return;
    final token = ++generation;
    waiting = true;
    report('در انتظار اجازهٔ میکروفون');
    final recorder = mic ??= widget.recorder?.call() ?? AudioRecorder();
    try {
      final allowed = await recorder.hasPermission();
      if (!mounted || generation != token) return;
      if (!allowed) {
        report('اجازه داده نشد. تمرین دیداری همچنان در دسترس است.');
        return;
      }
      final input = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );
      if (!mounted || generation != token) {
        await recorder.cancel();
        return;
      }
      takes.start();
      recording = true;
      void lost() {
        if (recording && generation == token) unawaited(interrupt());
      }

      stream = input.listen(
        (bytes) {
          if (!recording || generation != token) return;
          takes.add(bytes);
          if ((takes.pending?.length ?? 0) >= Takes.limit) unawaited(finish());
        },
        onDone: lost,
        onError: (_) => lost(),
      );
      states = recorder.onStateChanged().listen((s) {
        if (s != RecordState.record) lost();
      }, onError: (_) => lost());
      report('در حال ضبط · حداکثر یک دقیقه');
    } catch (_) {
      await interrupt(forceRecorder: true);
      report('ضبط در دسترس نیست. تمرین دیداری را ادامه بده.');
    } finally {
      waiting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> finish() async {
    if (!recording) return;
    recording = false;
    waiting = true;
    final token = generation;
    try {
      await mic?.stop();
      await stream?.cancel();
      await states?.cancel();
      if (token != generation) return;
      range = const RangeValues(0, 1);
      report(takes.finish() ? 'آمادهٔ بازشنیدن' : 'قطعه خیلی کوتاه بود.');
    } catch (_) {
      await interrupt(forceRecorder: true);
      report('ضبط کامل نشد.');
    } finally {
      waiting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> interrupt({bool forceRecorder = false}) {
    final active = cleanup;
    if (active != null) return active;
    final done = Completer<void>();
    cleanup = done.future;
    generation++;
    final capture = recording || forceRecorder;
    if (!disposing) report('در حال توقف صدا');
    recording = false;
    takes.cancel();
    final input = stream, notifications = states;
    stream = null;
    states = null;
    if (stop?.isCompleted == false) stop!.complete();
    var failed = false;
    Future<void> release(Future<void> Function() operation) async {
      try {
        await operation();
      } catch (_) {
        failed = true;
      }
    }

    Future.wait([
      if (capture && mic != null) release(mic!.cancel),
      if (input != null) release(input.cancel),
      if (notifications != null) release(notifications.cancel),
      if (player != null) release(player!.stop),
    ]).whenComplete(() {
      cleanup = null;
      done.complete();
      report(failed ? 'توقف صدا نیاز به بررسی دارد.' : 'پخش یا ضبط متوقف شد.');
    });
    return done.future;
  }

  Future<void> play({bool repeat = false}) async {
    if (cleanup != null ||
        playing ||
        recording ||
        waiting ||
        takes.clips.isEmpty) {
      return;
    }
    final token = ++generation;
    playing = true;
    stop = Completer<void>();
    report('پخش');
    try {
      final audio = player ??= AudioPlayer();
      for (final clip
          in repeat
              ? [takes.clips.first, takes.clips.first]
              : [...takes.clips]) {
        if (token != generation) break;
        final total = clip.length ~/ 32;
        final from = (total * range.start).floor(),
            to = (total * range.end).ceil();
        await withClip(wav(clip, from, to), (source) async {
          if (token != generation) return;
          final sub = audio.onPositionChanged.listen((d) {
            if (token == generation) {
              report('پخش · ${from + d.inMilliseconds} میلی‌ثانیه');
            }
          });
          final ended = audio.onPlayerComplete.listen((_) {
            if (token == generation && !stop!.isCompleted) stop!.complete();
          });
          try {
            await audio.setSource(source);
            if (token != generation) return;
            await audio.setPlaybackRate(rate);
            if (token != generation) return;
            if (stop!.isCompleted) stop = Completer<void>();
            await audio.resume();
            await stop!.future.timeout(const Duration(seconds: 100));
          } finally {
            await ended.cancel();
            await sub.cancel();
            await audio.release();
          }
        });
      }
      if (token == generation) report('پخش پایان یافت.');
    } catch (_) {
      if (token == generation) report('بازپخش کامل نشد.');
    } finally {
      playing = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    disposing = true;
    takes.clear();
    interrupt().whenComplete(() async {
      await mic?.dispose();
      await player?.dispose();
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = takes.clips.isEmpty ? 0 : takes.clips.first.length ~/ 32;
    return Scaffold(
      appBar: AppBar(title: const Text('بازشنیدن صدا')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(status),
            const SizedBox(height: 12),
            if (cleanup != null)
              const LinearProgressIndicator()
            else if (recording) ...[
              FilledButton(onPressed: finish, child: const Text('پایان ضبط')),
              TextButton(onPressed: interrupt, child: const Text('لغو ضبط')),
            ] else if (playing || waiting)
              OutlinedButton(onPressed: interrupt, child: const Text('توقف'))
            else ...[
              FilledButton(
                onPressed: record,
                child: Text(duration == 0 ? 'ضبط موقت' : 'ضبط دوم برای مقایسه'),
              ),
              if (duration > 0) ...[
                Text(
                  'از ${(duration * range.start).round()} تا ${(duration * range.end).round()} میلی‌ثانیه · محدودهٔ نسبی',
                ),
                // A RangeSlider overlay in Chromium can cover every semantic button.
                if (kIsWeb)
                  for (final start in [true, false])
                    Row(
                      children: [
                        Expanded(
                          child: Text(start ? 'آغاز قطعه' : 'پایان قطعه'),
                        ),
                        for (final direction in [-1, 1])
                          IconButton(
                            tooltip:
                                '${direction < 0 ? 'کاهش' : 'افزایش'} ${start ? 'آغاز' : 'پایان'}',
                            onPressed: () {
                              final step =
                                  (100 / duration).clamp(.01, .05) * direction;
                              setState(
                                () => range = start
                                    ? RangeValues(
                                        (range.start + step).clamp(
                                          0.0,
                                          (range.end - .05).clamp(0.0, 1.0),
                                        ),
                                        range.end,
                                      )
                                    : RangeValues(
                                        range.start,
                                        (range.end + step).clamp(
                                          (range.start + .05).clamp(0.0, 1.0),
                                          1.0,
                                        ),
                                      ),
                              );
                            },
                            icon: Icon(
                              direction < 0 ? Icons.remove : Icons.add,
                            ),
                          ),
                      ],
                    )
                else
                  RangeSlider(
                    values: range,
                    onChanged: (v) {
                      if (v.end - v.start >= .05) setState(() => range = v);
                    },
                  ),
                SegmentedButton<double>(
                  style: SegmentedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  segments: [
                    for (final v in [.75, 1.0, 1.25])
                      ButtonSegment(value: v, label: Text('$v×')),
                  ],
                  selected: {rate},
                  onSelectionChanged: (v) => setState(() => rate = v.single),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: play,
                  child: Text(takes.clips.length == 2 ? 'پخش نوبتی' : 'پخش'),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => play(repeat: true),
                  child: const Text('تکرار قطعهٔ اول'),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () {
                    takes.clear();
                    report('ضبط‌های موقت پاک شدند.');
                  },
                  child: const Text('حذف ضبط‌ها'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
