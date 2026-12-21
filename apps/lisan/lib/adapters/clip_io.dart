import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';

Future<void> withClip(Uint8List wav, Future<void> Function(Source) play) async {
  final dir = await Directory.systemTemp.createTemp('lisan-take-');
  try {
    final file = await File('${dir.path}/voice.wav').writeAsBytes(wav);
    await play(DeviceFileSource(file.path, mimeType: 'audio/wav'));
  } finally {
    await dir.delete(recursive: true);
  }
}
