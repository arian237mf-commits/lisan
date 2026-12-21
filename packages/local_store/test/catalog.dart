import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:learning_core/learning_core.dart';
import 'package:local_store/local_store.dart';
import 'package:test/test.dart';
import 'contract.dart';

List<int> fixture(int rev, {String right = 'allow', int format = 1}) {
  final assets = [
    for (final k in AssetKind.values)
      {
        'id': k.name,
        'kind': k.name,
        'edition': 'test-$rev',
        'work': 'synthetic',
        'author': 'fixture',
        'editor': 'fixture',
        'locator': 'test:1',
        'url': 'https://example.invalid/test',
        'register': 'test',
        'language': 'test',
        'script': 'test',
        'received': '2026-01-01',
        'holder': 'fixture',
        'permission': 'test only',
        'scope': 'test',
        'credit': 'synthetic test only',
        'expires': '2099-01-01',
        'consent': 'test only',
        'review': 'synthetic',
        'reviewer': 'fixture',
        'disputes': 'none',
        'status': 'fixture',
        'data': base64Encode([1, 2, 3]),
        'digest': sha256.convert([1, 2, 3]).toString(),
        'rights': {
          for (final use in AssetUse.values)
            use.name: {
              'state': use == AssetUse.display
                  ? right
                  : use == AssetUse.store
                  ? 'allow'
                  : 'unknown',
              'reason': 'test only',
            },
        },
      },
  ];
  return utf8.encode(
    jsonEncode({
      'id': 'demo',
      'revision': rev,
      'format': format,
      'assets': assets,
      'requires': [],
    }),
  );
}

void catalogs(Future<LocalLog> Function() open) {
  test(
    'verified staging, six rights ledgers, denied uses, rollback and recall survive reopen',
    () async {
      var log = await open();
      addTearDown(() => log.close());
      final now = DateTime.utc(2026, 1, 1);
      PackStore store() => PackStore(log, () => now);
      Future<void> install(
        List<int> raw, {
        bool cut = false,
        bool cancel = false,
        String? digest,
      }) => store().install(
        Stream.value(cut ? raw.sublist(0, 10) : raw),
        size: raw.length,
        digest: digest ?? sha256.convert(raw).toString(),
        cancelled: () => cancel,
      );
      await install(fixture(1));
      await log.begin(plan);
      await log.appendOnce(event('a', 0));
      for (final k in AssetKind.values) {
        expect(await store().read('demo', 1, k.name, AssetUse.display), [
          1,
          2,
          3,
        ]);
        await expectLater(
          store().read('demo', 1, k.name, AssetUse.train),
          throwsA(isA<PackFailure>()),
        );
      }
      for (final op in [
        () => install(fixture(2), cut: true),
        () => install(fixture(2), cancel: true),
        () => install(fixture(2, right: 'unknown')),
        () => install(fixture(2, format: 7)),
        () => install(fixture(2), digest: 'bad'),
      ]) {
        await expectLater(op(), throwsA(isA<PackFailure>()));
        expect(await store().active('demo'), 1);
      }
      await install(fixture(2));
      await log.close();
      log = await open();
      expect(await store().active('demo'), 2);
      expect((await log.resume('s')).plan.items.single.revision, 1);
      await store().rollback('demo');
      expect(await store().active('demo'), 1);
      await store().recall('demo', 1, 'letter', 'test invalid key');
      final flags = await store().invalidations();
      expect(flags['a'], EvidenceFlag.invalidKey);
      expect(
        Mastery.replay(
          await log.history(),
          await log.plans(),
          flags: flags,
        ).values.single.score,
        isNull,
      );
      await store().remove('demo', 1);
      expect(await store().active('demo'), isNull);
      expect(await store().invalidations(), flags);
      expect(await log.history(), hasLength(1));
      await expectLater(
        store().read('demo', 1, 'text', AssetUse.display),
        throwsA(isA<PackFailure>()),
      );
    },
  );
}
