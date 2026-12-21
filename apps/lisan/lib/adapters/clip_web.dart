import 'dart:js_interop';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external _Blob(JSArray<JSUint8Array> parts, JSObject options);
}

@JS('URL.createObjectURL')
external String _create(_Blob blob);
@JS('URL.revokeObjectURL')
external void _revoke(String url);

Future<void> withClip(Uint8List wav, Future<void> Function(Source) play) async {
  // Identical data URLs can reuse a released player without a prepared node.
  // Use a fresh local URL so the selected rate applies before each replay.
  final blob = _Blob(
    [wav.toJS].toJS,
    {'type': 'audio/wav'}.jsify() as JSObject,
  );
  final url = _create(blob);
  try {
    await play(UrlSource(url, mimeType: 'audio/wav'));
  } finally {
    _revoke(url);
  }
}
