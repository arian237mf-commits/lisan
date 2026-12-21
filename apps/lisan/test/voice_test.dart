import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:lisan/features/voice.dart';

void main() {
  test('PCM window, valid WAV and out of range refusal', () {
    final data = Uint8List.fromList(List.generate(32000, (i) => i % 251));
    final part = wav(data, 200, 700);
    expect(part.length, 16044);
    expect(part.sublist(44), data.sublist(6400, 22400));
    expect(ByteData.sublistView(part).getUint32(24, Endian.little), 16000);
    expect(() => wav(data, -1, 50), throwsRangeError);
    expect(() => wav(data, 900, 1100), throwsRangeError);
  });
  test('private take interrupted or deleted leaves no retained buffer', () {
    final clips = Takes();
    clips.start();
    clips.add(Uint8List(16000));
    clips.cancel();
    expect(clips.finish(), isFalse);
    expect(clips.clips, isEmpty);
    for (var i = 0; i < 2; i++) {
      clips.start();
      clips.add(Uint8List(16000));
      expect(clips.finish(), isTrue);
    }
    expect(clips.clips, hasLength(2));
    clips.clear();
    expect(clips.clips, isEmpty);
  });
}
