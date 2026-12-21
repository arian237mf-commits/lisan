import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lisan/adapters/clip_io.dart';

void main() {
  test(
    'temporary playback file removed on completion, cancel and playback error',
    () async {
      for (final fail in [false, true]) {
        late File file;
        final task = withClip(Uint8List(64), (source) async {
          file = File((source as DeviceFileSource).path);
          expect(await file.length(), 64);
          if (fail) throw StateError('interruption');
        });
        if (fail) {
          await expectLater(task, throwsStateError);
        } else {
          await task;
        }
        expect(await file.exists(), isFalse);
        expect(await file.parent.exists(), isFalse);
      }
    },
  );
}
