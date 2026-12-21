@TestOn('vm')
library;

import 'dart:io';
import 'package:test/test.dart';
import 'package:local_store/local_store.dart';
import 'package:learning_core/learning_core.dart';
import 'catalog.dart';
import "transfer.dart";
import 'contract.dart';

void main() {
  keyTest();
  test("real writer exits inside SQLite transaction", () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = "${dir.path}/crash.db";
    final child = await Process.run(Platform.resolvedExecutable, [
      "test/crash.dart",
      path,
    ]);
    expect(child.exitCode, 83, reason: child.stderr.toString());
    final s = await openLog(path);
    addTearDown(s.close);
    expect((await s.history()).single.id, "saved");
    expect((await s.resume("s")).cursor, 1);
    expect(await s.appendOnce(event("pending", 1)), isTrue);
    expect(await s.appendOnce(event("pending", 1)), isFalse);
  });
  group('memory', () {
    late MemoryLog memory;
    setUp(() => memory = MemoryLog());
    contract(() async => memory);
  });
  group('sqlite file', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync());
    tearDown(() => folder.deleteSync(recursive: true));
    catalogs(() => openLog('${folder.path}/test.db'));
    transfers(() => openLog('${folder.path}/test.db'));
    contract(() => openLog('${folder.path}/test.db'));
  });
}
