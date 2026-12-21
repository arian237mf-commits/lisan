import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:learning_core/learning_core.dart';
import 'package:local_store/local_store.dart';
import 'package:local_store/sync_server.dart';
import 'package:lisan/adapters/sync_http.dart';

void main() {
  test(
    'HTTP grants bind owner and device, revocation, two persistent SQLite clients and offline removal',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<LocalLog> db(String name) async {
        final log = await openLog('${dir.path}/$name.db');
        addTearDown(log.close);
        return log;
      }

      final hub = SyncHub(await db('server'), 'one');
      final grants = {'test-a': hub.grant('a'), 'test-b': hub.grant('b')};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen(syncHandler((t) => grants[t]));
      final uri = Uri.parse('http://127.0.0.1:${server.port}/v1/sync');
      expect(
        () => syncHttp(Uri.parse('http://example.invalid/v1/sync'), 'x'),
        throwsArgumentError,
      );
      final left = syncHttp(uri, 'test-a'), right = syncHttp(uri, 'test-b');
      final a = Sync(await db('a'), 'one', 'a')..enabled = true;
      final b = Sync(await db('b'), 'one', 'b')..enabled = true;
      await a.note('id', 'first');
      await b.note('id', 'second');
      await a.exchange(left);
      await b.exchange(right);
      expect((await a.exchange(left)).conflicts, ['note:id']);
      await expectLater(a.exchange(right), throwsA(isA<SyncDenied>()));
      final impostor = Sync(MemorySyncStorage(), 'other', 'a')..enabled = true;
      await expectLater(impostor.exchange(left), throwsA(isA<SyncDenied>()));
      await a.erase('note:id');
      await b.note('id', 'late');
      await a.exchange(left);
      grants.remove('test-b');
      await expectLater(b.exchange(right), throwsA(isA<SyncDenied>()));
      grants['test-b'] = hub.grant('b');
      expect((await b.exchange(right)).keys, isEmpty);
      expect((await a.exchange(left)).keys, isEmpty);
    },
  );
}
