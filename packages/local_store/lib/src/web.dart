import 'transfer.dart';
import 'dart:convert';
import 'package:idb_shim/idb_client_native.dart';
import 'package:learning_core/learning_core.dart';

const _tables = [
  'sessions',
  'events',
  'sequence',
  'children',
  'items',
  'metadata',
];
Future<LocalLog> openLog(String path) async {
  final db = await idbFactoryNative.open(
    path,
    version: 2,
    onUpgradeNeeded: (e) {
      for (final t in _tables) {
        if (!e.database.objectStoreNames.contains(t)) {
          e.database.createObjectStore(t, autoIncrement: t == 'sequence');
        }
      }
    },
  );
  return _WebLog(db);
}

class _WebLog implements LocalLog {
  @override
  Future<String?> readSync() async =>
      await _read("metadata").getObject("sync") as String?;
  @override
  Future<void> commitSync(String? expected, String replacement) =>
      _write((tx) async {
        final m = tx.objectStore("metadata");
        if (expected != await m.getObject("sync")) throw LogConflict();
        await m.put(replacement, "sync");
      });
  @override
  Future<String?> catalog() async =>
      await _read("metadata").getObject("catalog") as String?;
  @override
  Future<void> commitCatalog(String? expected, String replacement) =>
      _write((tx) async {
        final m = tx.objectStore("metadata");
        if (expected != await m.getObject("catalog")) throw LogConflict();
        await m.put(replacement, "catalog");
      });
  final Database db;
  _WebLog(this.db);

  Future<T> _write<T>(Future<T> Function(Transaction) action) async {
    final tx = db.transactionList(_tables, idbModeReadWrite);
    final done = tx.completed;
    try {
      final result = await action(tx);
      await done;
      return result;
    } catch (error) {
      try {
        tx.abort();
      } catch (_) {}
      try {
        await done;
      } catch (_) {}
      if (error.toString().contains('QuotaExceeded')) throw StorageQuota();
      rethrow;
    }
  }

  @override
  Future<void> begin(SessionPlan plan) => _write((tx) => _begin(tx, plan));
  Future<void> _begin(Transaction tx, SessionPlan plan) async {
    final sessions = tx.objectStore('sessions');
    final previous = await sessions.getObject(plan.id);
    if (previous != null) {
      if (jsonEncode(_decode(previous).plan) != jsonEncode(plan)) {
        throw LogConflict();
      }
      return;
    }
    final items = tx.objectStore('items');
    for (final item in plan.items) {
      final key = jsonEncode([item.id, item.pack, item.revision]);
      final old = await items.getObject(key);
      if (old != null && old != jsonEncode(item)) throw LogConflict();
      await items.put(jsonEncode(item), key);
    }
    await sessions.add(jsonEncode([plan, null]), plan.id);
  }

  Session _decode(Object? data) {
    if (data == null) throw LogConflict();
    final row = jsonDecode(data as String);
    return Session(
      SessionPlan.fromJson(row[0]),
      row[1] == null ? null : StudyEvent.fromJson(row[1]),
    );
  }

  ObjectStore _read(String name) =>
      db.transaction(name, idbModeReadOnly).objectStore(name);
  @override
  Future<Session> resume(String id) async =>
      _decode(await _read('sessions').getObject(id));
  @override
  Future<List<SessionPlan>> plans() async => [
    for (final r in await _read('sessions').getAll()) _decode(r).plan,
  ];
  @override
  Future<bool> appendOnce(StudyEvent e, {void Function()? afterInsert}) =>
      _write((tx) => _append(tx, e, afterInsert));
  Future<bool> _append(
    Transaction tx,
    StudyEvent e,
    void Function()? afterInsert,
  ) async {
    final sessions = tx.objectStore('sessions'),
        events = tx.objectStore('events'),
        children = tx.objectStore('children');
    final s = _decode(await sessions.getObject(e.session));
    Future<StudyEvent?> lookup(String? id) async {
      if (id == null) return null;
      final raw = await events.getObject(id);
      return raw == null
          ? null
          : StudyEvent.fromJson(jsonDecode(raw as String));
    }

    if (!admit(
      e,
      s,
      await lookup(e.id),
      await lookup(e.parent),
      e.parent != null && await children.getObject(e.parent!) != null,
    )) {
      return false;
    }
    await events.add(jsonEncode(e), e.id);
    afterInsert?.call();
    await tx.objectStore('sequence').add(e.id);
    if (e.parent != null) await children.add(e.id, e.parent!);
    await sessions.put(jsonEncode([s.plan, e]), e.session);
    return true;
  }

  @override
  Future<List<StudyEvent>> history() async {
    final tx = db.transactionList(['sequence', 'events'], idbModeReadOnly);
    return _history(tx);
  }

  Future<List<StudyEvent>> _history(Transaction tx) async {
    final ids = await tx.objectStore('sequence').getAll();
    final events = tx.objectStore('events');
    return Future.wait(
      ids.map(
        (id) async => StudyEvent.fromJson(
          jsonDecode(await events.getObject(id) as String),
        ),
      ),
    );
  }

  @override
  Future<void> close() async => db.close();

  Future<Transfer> _snapshot(Transaction tx) async => Transfer.restore(
    [
      for (final s in await tx.objectStore('sessions').getAll())
        _decode(s).plan,
    ],
    await _history(tx),
    await tx.objectStore('metadata').getObject('extra') as String?,
  );
  @override
  Future<Transfer> snapshot() =>
      _snapshot(db.transactionList(_tables, idbModeReadOnly));
  @override
  Future<void> replace(Transfer data, String expected) => _write((tx) async {
    if ((await _snapshot(tx)).fingerprint != expected) throw LogConflict();
    for (final t in _tables) {
      if (t != 'metadata') await tx.objectStore(t).clear();
    }
    for (final p in data.sessions) {
      await _begin(tx, p);
    }
    for (final e in data.events) {
      await _append(tx, e, null);
    }
    await tx.objectStore('metadata').put(data.extra, 'extra');
  });
}
