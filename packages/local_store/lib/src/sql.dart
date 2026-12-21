import 'transfer.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ffi';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart' hide Session;
import 'package:learning_core/learning_core.dart';
import 'schema.dart';

Future<LocalLog> openLog(String path) async {
  if (Platform.isLinux) {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  }
  final db = sqlite3.open(path);
  try {
    db.execute('PRAGMA foreign_keys=ON; PRAGMA busy_timeout=3000;');
    if (db.userVersion == 0 &&
        db.select('SELECT name FROM sqlite_master').isEmpty) {
      db.execute(schema);
    }
    if (db.userVersion != 2 ||
        db.select('PRAGMA foreign_keys').single.values.first != 1) {
      throw const FormatException('incompatible database');
    }
    db.execute(
      'CREATE INDEX IF NOT EXISTS event_by_parent ON event(parent_id)',
    );
    db.execute(
      'CREATE TABLE IF NOT EXISTS local_metadata(id INTEGER PRIMARY KEY, body TEXT NOT NULL)',
    );
    return _SqlLog(db);
  } catch (_) {
    db.dispose();
    rethrow;
  }
}

class _SqlLog implements LocalLog {
  String? _readSync() => db
      .select("SELECT body FROM local_metadata WHERE id=3")
      .firstOrNull?["body"];
  @override
  Future<String?> readSync() async => _readSync();
  @override
  Future<void> commitSync(String? expected, String replacement) async =>
      _write(() {
        if (expected != _readSync()) throw LogConflict();
        db.execute("INSERT OR REPLACE INTO local_metadata VALUES(3,?)", [
          replacement,
        ]);
      });
  String? _catalog() => db
      .select("SELECT body FROM local_metadata WHERE id=2")
      .firstOrNull?["body"];
  @override
  Future<String?> catalog() async => _catalog();
  @override
  Future<void> commitCatalog(String? expected, String replacement) async =>
      _write(() {
        if (expected != _catalog()) throw LogConflict();
        db.execute("INSERT OR REPLACE INTO local_metadata VALUES(2,?)", [
          replacement,
        ]);
      });
  final Database db;
  _SqlLog(this.db);
  T _write<T>(T Function() action) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      db.execute('COMMIT');
      return result;
    } catch (error) {
      if (!db.autocommit) db.execute('ROLLBACK');
      if (error is SqliteException && error.resultCode == 13) {
        throw StorageQuota();
      }
      rethrow;
    }
  }

  @override
  Future<void> begin(SessionPlan plan) async => _write(() => _begin(plan));
  void _begin(SessionPlan plan) {
    final old = db.select('SELECT plan FROM session WHERE id=?', [plan.id]);
    if (old.isNotEmpty) {
      if (old.single['plan'] != jsonEncode(plan)) throw LogConflict();
      return;
    }
    for (final i in plan.items) {
      final ref = [i.id, i.pack, i.revision];
      // A reference in history confers no distribution rights.
      db.execute(
        "INSERT OR IGNORE INTO pack VALUES (?,?,'reference-only','unknown')",
        [i.pack, i.revision],
      );
      db.execute("INSERT OR IGNORE INTO concept VALUES (?,'concept',?)", [
        i.concept,
        i.concept,
      ]);
      final row = db.select(
        'SELECT body FROM item WHERE id=? AND pack_id=? AND rev=?',
        ref,
      );
      if (row.isEmpty) {
        db.execute('INSERT INTO item VALUES (?,?,?,?,?,?,?,?)', [
          ...ref,
          i.concept,
          i.sense,
          i.register,
          i.family,
          jsonEncode(i),
        ]);
      } else if (row.single['body'] != jsonEncode(i)) {
        throw LogConflict();
      }
    }
    db.execute("INSERT INTO session VALUES (?,?,?,?,0,'planned')", [
      plan.id,
      plan.owner,
      jsonEncode(plan),
      plan.zone,
    ]);
  }

  StudyEvent _event(Row r) => StudyEvent.fromJson(jsonDecode(r['payload']));
  Session _resume(String id) {
    final rows = db.select(
      'SELECT plan,cursor,state,(SELECT payload FROM event WHERE session_id=session.id ORDER BY rowid DESC LIMIT 1) AS payload FROM session WHERE id=?',
      [id],
    );
    if (rows.isEmpty) throw LogConflict();
    final r = rows.single;
    final s = Session(
      SessionPlan.fromJson(jsonDecode(r['plan'])),
      r['payload'] == null ? null : _event(r),
    );
    if (s.cursor != r['cursor'] || s.phase.name != r['state']) {
      throw LogConflict();
    }
    return s;
  }

  @override
  Future<Session> resume(String id) async => _resume(id);
  @override
  Future<List<SessionPlan>> plans() async => [
    for (final row in db.select('SELECT plan FROM session'))
      SessionPlan.fromJson(jsonDecode(row['plan'])),
  ];
  StudyEvent? _find(String? id) {
    if (id == null) return null;
    final row = db.select('SELECT payload FROM event WHERE id=?', [id]);
    return row.isEmpty ? null : _event(row.single);
  }

  @override
  Future<bool> appendOnce(StudyEvent e, {void Function()? afterInsert}) async =>
      _write(() => _append(e, afterInsert));
  bool _append(StudyEvent e, void Function()? afterInsert) {
    final s = _resume(e.session);
    if (!admit(
      e,
      s,
      _find(e.id),
      _find(e.parent),
      e.parent != null &&
          db.select('SELECT 1 FROM event WHERE parent_id=?', [
            e.parent,
          ]).isNotEmpty,
    )) {
      return false;
    }
    final i = e.item;
    db.execute('INSERT INTO event VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', [
      e.id,
      e.session,
      i?.id,
      i?.pack,
      i?.revision,
      i?.skill ?? 'session',
      i?.direction ?? 'session',
      i?.rubric ?? 1,
      e.kind.name,
      e.result?.name,
      e.help ? 1 : 0,
      e.utc.toIso8601String(),
      e.durationMs,
      jsonEncode(e),
      e.parent,
    ]);
    afterInsert?.call();
    db.execute('UPDATE session SET cursor=?,state=? WHERE id=?', [
      e.cursor,
      e.phase.name,
      e.session,
    ]);
    return true;
  }

  @override
  Future<List<StudyEvent>> history() async => db
      .select('SELECT payload FROM event ORDER BY rowid')
      .map(_event)
      .toList();
  @override
  Future<void> close() async => db.dispose();

  Transfer _snapshot() => Transfer.restore(
    [
      for (final row in db.select('SELECT plan FROM session'))
        SessionPlan.fromJson(jsonDecode(row['plan'])),
    ],
    db.select('SELECT payload FROM event ORDER BY rowid').map(_event).toList(),
    db
        .select('SELECT body FROM local_metadata WHERE id=1')
        .firstOrNull?['body'],
  );
  @override
  Future<Transfer> snapshot() async => _write(_snapshot);
  @override
  Future<void> replace(Transfer data, String expected) async => _write(() {
    if (_snapshot().fingerprint != expected) throw LogConflict();
    db.execute(
      'DELETE FROM projection; DELETE FROM event; DELETE FROM session;',
    );
    for (final p in data.sessions) {
      _begin(p);
    }
    for (final e in data.events) {
      _append(e, null);
    }
    db.execute('INSERT OR REPLACE INTO local_metadata VALUES(1,?)', [
      data.extra,
    ]);
  });
}
