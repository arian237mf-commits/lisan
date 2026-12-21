@TestOn('browser')
library;

import 'package:test/test.dart';
import 'package:local_store/local_store.dart';
import 'package:idb_shim/idb_client_native.dart';
import "package:web/web.dart" as web;
import "dart:js_interop";
import "package:learning_core/learning_core.dart";
import 'catalog.dart';
import "transfer.dart";
import 'contract.dart';
import 'sync_contract.dart';

void main() {
  syncContract((name) async {
    final db = "test-sync-$name";
    await idbFactoryNative.deleteDatabase(db);
    final log = await openLog(db);
    addTearDown(() async {
      await log.close();
      await idbFactoryNative.deleteDatabase(db);
    });
    return log;
  });
  group('IndexedDB', () {
    const name = 'lisan-test-contract';
    setUp(() => idbFactoryNative.deleteDatabase(name));
    tearDown(() => idbFactoryNative.deleteDatabase(name));
    catalogs(() => openLog(name));
    transfers(() => openLog(name));
    contract(() => openLog(name));
    test("1 MiB, Cache Storage eviction and simulated quota refusal", () async {
      final store = await openLog(name);
      await store.begin(plan);
      final data = "x" * (1024 * 1024);
      await store.appendOnce(event("saved", 0, data: data));
      await expectLater(
        store.appendOnce(
          event("next", 1),
          afterInsert: () => throw StorageQuota(),
        ),
        throwsA(isA<StorageQuota>()),
      );
      await store.close();
      await web.window.caches.open(name).toDart;
      expect((await web.window.caches.delete(name).toDart).toDart, isTrue);
      final restored = await openLog(name);
      addTearDown(restored.close);
      expect((await restored.history()).single.data.length, data.length);
      expect((await restored.resume("s")).cursor, 1);
    });
  });
}
