import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';

Future<void> withClip(Uint8List wav, Future<void> Function(Source) play) =>
    play(BytesSource(wav, mimeType: 'audio/wav'));
