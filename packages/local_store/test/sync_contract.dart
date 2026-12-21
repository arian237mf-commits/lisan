import 'dart:convert';
import 'package:learning_core/learning_core.dart';
import 'package:test/test.dart';
import 'contract.dart';

void syncContract(Future<SyncStorage> Function(String) open) {
  test(
    'SYN01 concurrency, clock, offline delete, stale reset and single scheduling',
    () async {
      final x = await open('x'), y = await open('y'), hub = await open('hub');
      final a = Sync(x, 'user', 'x'), b = Sync(y, 'user', 'y');
      final server = SyncHub(hub, 'user');
      final left = server.grant('x'), right = server.grant('y');
      await expectLater(a.exchange(left), throwsA(isA<SyncDenied>()));
      a.enabled = b.enabled = true;
      await a.note('n', 'one');
      await a.setting('minutes', '15');
      await a.review(
        event('a', 1, data: 'private book secret key audio'),
        turn: 1,
      );
      await b.note('n', 'two');
      await b.setting('minutes', '60');
      await b.review(event('b', 1), turn: 1);
      expect(
        (await a.exchange(left, now: DateTime.utc(2000))).clockWarning,
        isTrue,
      );
      await b.exchange(right);
      final merged = await a.exchange(left);
      expect(merged.values('note:n').toSet(), {'one', 'two'});
      expect(merged.values('setting:minutes').toSet(), {'60', '15'});
      expect(merged.conflicts, hasLength(2));
      expect(merged.reviews, hasLength(2));
      expect(merged.schedule, hasLength(1));
      expect(await hub.readSync(), isNot(contains('private')));
      expect(await hub.readSync(), isNot(contains('audio')));
      await b.note('n', 'offline');
      await a.erase('note:n');
      await a.setting('minutes', '15');
      await a.exchange(left);
      final finalB = await b.exchange(right);
      expect(finalB.values('note:n'), isEmpty);
      expect(finalB.conflicts, isEmpty);
      expect(finalB.values('setting:minutes'), ['15']);
      expect((await a.exchange(left)).cursor, finalB.cursor);
      await b.note('kept', 'pending');
      await a.note('new', 'fresh');
      await a.exchange(left);
      await server.expire();
      final old = await y.readSync();
      final preview = await b.exchange(right);
      expect(preview.reset, isTrue);
      expect(await y.readSync(), old);
      await b.exchange(right, acceptReset: true);
      expect((await b.exchange(right)).values('note:kept'), ['pending']);
      expect((await a.exchange(left)).values('note:n'), isEmpty);
    },
  );
  test(
    'SYN02 authenticated identity, revoked grant, retry after lost ack and CAS',
    () async {
      final s = await open('s'), h = await open('h');
      final c = Sync(s, 'u', 'd')..enabled = true;
      final hub = SyncHub(h, 'u');
      final grant = hub.grant('d');
      await c.note('n', 'first');
      final before = await s.readSync();
      await expectLater(
        c.exchange((body) async {
          await grant(body);
          throw SyncUnavailable();
        }),
        throwsA(isA<SyncUnavailable>()),
      );
      expect(await s.readSync(), before);
      final first = await c.exchange(grant);
      expect(first.values('note:n'), ['first']);
      expect(first.cursor, 1);
      await expectLater(
        c.exchange(hub.grant('other')),
        throwsA(isA<SyncDenied>()),
      );
      await expectLater(
        c.exchange(SyncHub(await open('other'), 'v').grant('d')),
        throwsA(isA<SyncDenied>()),
      );
      await expectLater(c.setting('apiKey', 'secret'), throwsFormatException);
      await expectLater(c.erase('audio:f'), throwsFormatException);
      await expectLater(
        c.exchange((data) async {
          await c.note('n', 'changed');
          return grant(data);
        }),
        throwsA(isA<LogConflict>()),
      );
      expect((await c.exchange(grant)).values('note:n'), ['changed']);
      c.enabled = false;
      await expectLater(c.exchange(grant), throwsA(isA<SyncDenied>()));
      expect(jsonDecode((await s.readSync())!)['owner'], 'u');
    },
  );
}
