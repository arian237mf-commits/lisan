import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lisan/features/voice.dart';
import 'package:record/record.dart';

class Device extends Fake implements AudioRecorder {
  final chunks = StreamController<Uint8List>();
  final state = StreamController<RecordState>.broadcast();
  final request = Completer<bool>();
  final cleanup = Completer<void>();
  int starts = 0, cancels = 0, stops = 0;
  @override
  Future<bool> hasPermission({bool request = true}) => this.request.future;
  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    starts++;
    expect(config.audioInterruption, AudioInterruptionMode.pause);
    return chunks.stream;
  }

  @override
  Stream<RecordState> onStateChanged() => state.stream;
  @override
  Future<void> cancel() async {
    cancels++;
    await cleanup.future;
  }

  @override
  Future<String?> stop() async {
    stops++;
    return null;
  }

  @override
  Future<void> dispose() async {
    await state.close();
  }
}

void main() {
  test(
    'a single large PCM chunk cannot exceed a minute or leave a partial sample',
    () {
      final t = Takes()
        ..start()
        ..add(Uint8List(32000 * 61 + 1));
      expect(t.pending!.length, 32000 * 60);
      expect(t.finish(), true);
      expect(t.clips.single.length, 32000 * 60);
      t.start();
      t.add(Uint8List(3201));
      expect(t.finish(), true);
      expect(t.clips.last.length, 3200);
    },
  );
  Future<Device> begin(WidgetTester t, {bool allow = true}) async {
    final d = Device();
    await t.pumpWidget(MaterialApp(home: VoiceLab(recorder: () => d)));
    await t.tap(find.text('ضبط موقت'));
    await t.pump();
    if (allow) {
      d.request.complete(true);
      await t.pumpAndSettle();
      d.chunks.add(Uint8List(16000));
      await t.pump();
      expect(find.text('پایان ضبط'), findsOneWidget);
    }
    return d;
  }

  for (final cause in [
    'inactive',
    'pausedByRecorder',
    'streamEnded',
    'streamError',
  ]) {
    testWidgets(
      'simulated interruption ($cause) releases input before retry and discards unfinished speech',
      (t) async {
        final d = await begin(t);
        switch (cause) {
          case 'inactive':
            t.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
          case 'pausedByRecorder':
            d.state.add(RecordState.pause);
          case 'streamEnded':
            unawaited(d.chunks.close());
          case 'streamError':
            d.chunks.addError(StateError('disconnected'));
        }
        await t.pump();
        await t.pump();
        expect(d.cancels, 1);
        expect(find.text('ضبط موقت'), findsNothing);
        d.cleanup.complete();
        // Cancellation of an SDK StreamSubscription may finish in the root zone.
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pump();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(d.stops, 0);
        expect(d.state.hasListener, false);
        expect(d.chunks.hasListener, false);
        expect(find.text('پخش'), findsNothing);
        expect(find.text('ضبط موقت'), findsOneWidget);
      },
    );
  }
  testWidgets('cancelled permission request cannot start late capture', (
    t,
  ) async {
    final d = await begin(t, allow: false);
    await t.tap(find.text('توقف'));
    await t.pump();
    d.request.complete(true);
    await t.pumpAndSettle();
    expect(d.starts, 0);
    expect(find.text('ضبط موقت'), findsOneWidget);
  });
}
