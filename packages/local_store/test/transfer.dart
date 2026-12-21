import 'package:learning_core/learning_core.dart';
import "package:crypto/crypto.dart";
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:local_store/local_store.dart';
import 'package:test/test.dart';
import 'contract.dart';

void transfers(Future<LocalLog> Function() open) {
  test(
    'round trip, explicit preview, backup, repeated import, stale approval and rollback',
    () async {
      final log = await open();
      addTearDown(log.close);
      await log.begin(plan);
      await log.appendOnce(event('a', 0));
      final original = await log.snapshot();
      final zip = original.encode();
      await expectLater(
        log.replace(Transfer([plan], [event("bad", 4)]), original.fingerprint),
        throwsA(isA<LogConflict>()),
      );
      expect((await log.snapshot()).encode(), zip);
      expect((await Transfer.read(zip)).encode(), zip);
      await log.appendOnce(event('b', 1));
      final restore = await Restore.preview(log, zip);
      expect(restore.removed, 1);
      expect(await log.history(), hasLength(2));
      await restore.apply();
      expect(await log.history(), hasLength(1));
      await (await Restore.preview(log, zip)).apply();
      expect(await log.history(), hasLength(1));
      final revert = await Restore.preview(log, restore.backup);
      await revert.apply();
      expect(await log.history(), hasLength(2));
      await log.appendOnce(event('c', 2));
      await expectLater(restore.apply(), throwsA(isA<LogConflict>()));
      expect(await log.history(), hasLength(3));
    },
  );
  test(
    'corrupt, traversal, unsupported and truncated import leave prior state',
    () async {
      final log = await open();
      addTearDown(log.close);
      await log.begin(plan);
      final zip = (await log.snapshot()).encode();
      final corrupt = zip.toList()..[45] ^= 1;
      final bad = Archive()
        ..addFile(ArchiveFile.string('../settings.json', '{}'));
      for (final bytes in [
        corrupt,
        zip.sublist(0, zip.length - 12),
        ZipEncoder().encode(bad),
        fixture(99),
      ]) {
        await expectLater(Restore.preview(log, bytes), throwsFormatException);
        expect((await log.snapshot()).encode(), zip);
      }
    },
  );
  test(
    'v1 migration, separate notes, optional voice and restricted references only',
    () async {
      final old = await Transfer.read(fixture(1));
      expect(old.settings['lang'], 'fa');
      expect(old.notes, isEmpty);
      final source = Transfer(
        [plan],
        [event('a', 0)],
        settings: {'lang': 'fa'},
        notes: [
          {'id': 'n', 'text': 'personal'},
        ],
        audio: {
          'one': [1, 2, 3],
        },
      );
      expect((await Transfer.read(source.encode())).audio, isEmpty);
      final withAudio = source.encode(includeAudio: true);
      final copy = await Transfer.read(withAudio);
      expect(copy.audio['one'], [1, 2, 3]);
      expect(copy.notes, source.notes);
      final log = await open();
      addTearDown(log.close);
      await (await Restore.preview(log, withAudio)).apply();
      expect((await log.snapshot()).encode(includeAudio: true), withAudio);
      final names = ZipDecoder()
          .decodeBytes(withAudio)
          .files
          .map((f) => f.name);
      expect(
        names,
        containsAll(['annotations.jsonl', 'audio/one', 'packs.json']),
      );
      expect(names.any((p) => p.startsWith('content/')), isFalse);
    },
  );
}

List<int> fixture(int version) {
  final files = {
    'events.jsonl': '',
    'settings.json': '{"lang":"fa"}',
    'sessions.json': '[]',
    'packs.json': '[]',
  };
  final manifest = {
    'version': version,
    'events': 0,
    'sessions': 0,
    'files': {
      for (final f in files.entries)
        f.key: sha256.convert(utf8.encode(f.value)).toString(),
    },
  };
  final a = Archive();
  for (final f in {...files, 'manifest.json': jsonEncode(manifest)}.entries) {
    a.addFile(
      ArchiveFile.string(f.key, f.value)..compression = CompressionType.none,
    );
  }
  return ZipEncoder().encode(a);
}
