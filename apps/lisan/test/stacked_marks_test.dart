import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_store/local_store.dart';

void main() {
  testWidgets(
    'kit grammar token with combining marks, rendered unchanged and distinct from index',
    (tester) async {
      // From docs/content.md, grammar exercise only. No sacred text.
      const original = 'الطَّالِبُ';
      final line = SearchLine(original);
      expect(line.key, 'الطالب');
      expect(line.rawRange(2, 3), (2, 5));
      await (FontLoader('NotoArabic')..addFont(
            rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf'),
          ))
          .load();
      Future<Uint8List> render(String raw) async {
        final key = GlobalKey();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: Container(
                  width: 320,
                  height: 128,
                  color: Colors.white,
                  alignment: Alignment.center,
                  child: Text(
                    raw,
                    style: const TextStyle(
                      fontFamily: 'NotoArabic',
                      fontSize: 48,
                      color: Colors.black,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(find.text(raw)).data, raw);
        final layer =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        return (await tester.runAsync(() async {
          final image = await layer.toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          return png!.buffer.asUint8List();
        }))!;
      }

      final marked = await render(original);
      final bare = await render(line.key);
      expect(marked, isNot(orderedEquals(bare)));
      final folder = Platform.environment['LISAN_DIAGNOSTIC_DIR'];
      if (folder != null) {
        for (final e in {'marks': marked, 'index': bare}.entries) {
          final f = File('$folder/${e.key}.png');
          await tester.runAsync(() async {
            await f.create(exclusive: true);
            await f.writeAsBytes(e.value);
          });
        }
      }
    },
  );
}
