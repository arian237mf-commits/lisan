@TestOn('vm')
library;

import 'dart:io';
import 'package:local_store/local_store.dart';
import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';
import 'sync_contract.dart';

void main() {
  group('memory', () => syncContract((_) async => MemorySyncStorage()));
  group('SQLite', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync());
    tearDown(() => dir.deleteSync(recursive: true));
    syncContract((name) async {
      final log = await openLog('${dir.path}/$name.db');
      addTearDown(log.close);
      return log;
    });
  });
}
