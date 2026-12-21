import 'dart:convert';
import 'dart:math';
import 'journal.dart';

abstract interface class SyncStorage {
  Future<String?> readSync();
  Future<void> commitSync(String? expected, String replacement);
}

class MemorySyncStorage implements SyncStorage {
  String? _value;
  @override
  Future<String?> readSync() async => _value;
  @override
  Future<void> commitSync(String? expected, String replacement) async {
    if (expected != _value) throw LogConflict();
    _value = replacement;
  }
}

typedef SyncMessage = Map<String, dynamic>;
typedef Exchange = Future<SyncMessage> Function(SyncMessage);

class SyncDenied implements Exception {}

class SyncUnavailable implements Exception {}

class SyncRateLimit implements Exception {
  final int seconds;
  SyncRateLimit(this.seconds);
}

void _require(bool b) {
  if (!b) throw const FormatException('invalid sync message');
}

bool _id(Object? s) =>
    s is String && RegExp(r'^[a-zA-Z0-9_:.-]{1,180}$').hasMatch(s);
String _nonce() {
  final rng = Random.secure();
  return base64Url.encode(List.generate(18, (_) => rng.nextInt(256)));
}

void _check(String key, Object? value) {
  final parts = key.split(':');
  _require(_id(key) && parts.length >= 2 && parts[1].isNotEmpty);
  switch (parts.first) {
    case 'note':
      _require(
        value == null ||
            value is String && value.trim().isNotEmpty && value.length <= 2048,
      );
    case 'setting':
      _require(
        key == 'setting:minutes' &&
            (value == null || value == '15' || value == '60'),
      );
    case 'event':
      if (value != null) {
        _require(
          value is List &&
              value.length == 5 &&
              _id(value[0]) &&
              value[1] is int &&
              value[1] >= 0 &&
              value[2] is int &&
              value[2] >= 0 &&
              Outcome.values.any((o) => o.name == value[3]) &&
              value[4] is bool,
        );
      }
    default:
      throw const FormatException('disallowed scope');
  }
}

class SyncView {
  final int cursor;
  final bool reset, clockWarning;
  final SyncMessage _rows;
  SyncView._(this.cursor, this._rows, this.reset, this.clockWarning);
  Iterable<String> get keys => _rows.keys.where((k) => values(k).isNotEmpty);
  List<dynamic> values(String k) =>
      List.unmodifiable(_rows[k]?['values'] ?? []);
  Iterable<String> get conflicts => keys.where((k) => values(k).length > 1);
  List<
    ({
      String id,
      String card,
      int turn,
      int logical,
      String outcome,
      bool helped,
    })
  >
  get reviews {
    final all = [
      for (final k in keys.where((k) => k.startsWith('event:')))
        (
          id: k,
          card: values(k).single[0] as String,
          turn: values(k).single[1] as int,
          logical: values(k).single[2] as int,
          outcome: values(k).single[3] as String,
          helped: values(k).single[4] as bool,
        ),
    ];
    all.sort((a, b) {
      if (a.turn != b.turn) return a.turn.compareTo(b.turn);
      if (a.logical != b.logical) return a.logical.compareTo(b.logical);
      return a.id.compareTo(b.id);
    });
    return all;
  }

  /// One deterministic input per turn. Never grade an assisted attempt.
  Map<(String, int), String> get schedule => {
    for (final r in reviews)
      if (!r.helped && (r.outcome == 'pass' || r.outcome == 'fail'))
        (r.card, r.turn): r.id,
  };
}

class Sync {
  final SyncStorage storage;
  final String owner, device, origin;
  bool enabled = false;
  Sync(this.storage, this.owner, this.device, {this.origin = 'local'}) {
    _require(_id(owner) && _id(device));
  }
  SyncMessage _local(String? raw) {
    final SyncMessage data = raw == null
        ? {
            'owner': owner,
            'device': device,
            'origin': origin,
            'cursor': 0,
            'rows': <String, dynamic>{},
            'pending': <String, dynamic>{},
          }
        : jsonDecode(raw);
    if (data['owner'] != owner ||
        data['device'] != device ||
        data['origin'] != origin) {
      throw SyncDenied();
    }
    return data;
  }

  Future<void> note(String key, String value) => _enqueue('note:$key', value);
  Future<void> setting(String key, String value) =>
      _enqueue('setting:$key', value);
  Future<void> erase(String key) => _enqueue(key, null);
  Future<void> review(StudyEvent event, {required int turn}) async {
    if (event.kind != ActionKind.attempt ||
        event.item == null ||
        event.result == null) {
      throw const FormatException();
    }
    await _enqueue('event:$device:${event.id}', [
      event.item!.id,
      turn,
      event.sequence,
      event.result!.name,
      event.help,
    ]);
  }

  Future<void> _enqueue(String key, Object? value) async {
    if (!enabled) throw SyncDenied();
    _check(key, value);
    final old = await storage.readSync();
    final data = _local(old);
    final row = data['rows'][key];
    if (row != null && value != null) {
      if ((row['values'] as List).isEmpty) throw LogConflict();
      if (key.startsWith('event:')) {
        if (jsonEncode(row['values'].single) != jsonEncode(value)) {
          throw LogConflict();
        }
        return;
      }
    }
    final previous = data['pending'][key];
    if (previous != null &&
        value != null &&
        (previous[1] == null ||
            key.startsWith('event:') &&
                jsonEncode(previous[1]) != jsonEncode(value))) {
      throw LogConflict();
    }
    data['pending'][key] = [row?['version'] ?? 0, value, _nonce()];
    if (value == null) data['rows'].remove(key);
    _require((data['pending'] as Map).length <= 500);
    await storage.commitSync(old, jsonEncode(data));
  }

  Future<SyncView> exchange(
    Exchange send, {
    DateTime? now,
    bool acceptReset = false,
  }) async {
    if (!enabled) throw SyncDenied();
    final old = await storage.readSync();
    final local = _local(old);
    final request = {
      'request_id': _nonce(),
      'owner': owner,
      'device': device,
      'cursor': local['cursor'],
      'changes': local['pending'],
    };
    _require(utf8.encode(jsonEncode(request)).length <= 512 * 1024);
    final reply = await send(request);
    if (!enabled ||
        reply['owner'] != owner ||
        reply['device'] != device ||
        reply['request_id'] != request['request_id']) {
      throw SyncDenied();
    }
    final rows = reply['rows'] as SyncMessage;
    final cursor = reply['cursor'] as int;
    _require(cursor >= local['cursor']);
    for (final k in rows.keys) {
      final r = rows[k];
      _require(
        r['version'] is int && r['version'] > 0 && r['version'] <= cursor,
      );
      _check(k, null);
      for (final value in r['values'] as List) {
        _require(value != null);
        _check(k, value);
      }
    }
    final reset = reply['reset'] as bool;
    final diff =
        ((now ?? DateTime.now()).millisecondsSinceEpoch -
                (reply['time'] as int))
            .abs();
    final view = SyncView._(cursor, rows, reset, diff > 300000);
    if (reset && !acceptReset) return view;
    if (reset) {
      (local['pending'] as Map).removeWhere(
        (k, _) => rows[k] != null && (rows[k]['values'] as List).isEmpty,
      );
    } else {
      local['pending'] = {};
    }
    local['cursor'] = cursor;
    local['rows'] = rows;
    await storage.commitSync(old, jsonEncode(local));
    return view;
  }
}

/// One durable store per authenticated owner. The adapter determines the grant.
class SyncHub {
  final SyncStorage db;
  final String owner;
  SyncHub(this.db, this.owner);
  SyncMessage _load(String? old) {
    final SyncMessage data = old == null
        ? {
            'owner': owner,
            'cursor': 0,
            'rows': <String, dynamic>{},
            'floor': 0,
            'seen': <String, dynamic>{},
          }
        : jsonDecode(old);
    if (data['owner'] != owner) throw SyncDenied();
    return data;
  }

  Future<void> expire() async {
    final old = await db.readSync();
    final data = _load(old);
    data['floor'] = data['cursor'];
    data['seen'] = {};
    await db.commitSync(old, jsonEncode(data));
  }

  Exchange grant(String device) => (body) async {
    if (body['owner'] != owner || body['device'] != device) throw SyncDenied();
    _require(
      body.length == 5 &&
          _id(body['request_id']) &&
          body['changes'] is Map &&
          body['changes'].length <= 500,
    );
    final old = await db.readSync();
    final data = _load(old);
    final rows = data['rows'] as SyncMessage;
    final int cursor = body['cursor'];
    _require(cursor >= 0 && cursor <= data['cursor']);
    final reset = cursor < data['floor'];
    if (!reset) {
      for (final entry in (body['changes'] as Map).entries) {
        final String key = entry.key;
        final op = entry.value as List;
        _require(
          op.length == 3 &&
              _id(op[2]) &&
              op[0] is int &&
              op[0] >= 0 &&
              op[0] <= cursor,
        );
        final value = op[1];
        _check(key, value);
        final changeId = jsonEncode([device, op[2]]);
        if (data['seen'][changeId] != null) continue;
        final row = rows[key];
        final values = [...?row?['values'] as List?];
        if (row != null) {
          if (values.isEmpty) continue; // Never reuse a deleted identifier.
          if (value != null && key.startsWith('event:')) {
            if (jsonEncode(values.single) != jsonEncode(value)) {
              throw LogConflict();
            }
            continue;
          }
        }
        if (value == null || row == null || row['version'] == op[0]) {
          values.clear();
        }
        if (value != null && !values.contains(value)) values.add(value);
        data['cursor']++;
        rows[key] = {'version': data['cursor'], 'values': values};
        data['seen'][changeId] = data['cursor'];
      }
    }
    final reply = <String, dynamic>{
      'owner': owner,
      'device': device,
      'request_id': body['request_id'],
      'cursor': data['cursor'],
      'reset': reset,
      'rows': rows,
      'time': DateTime.now().millisecondsSinceEpoch,
    };
    _require(utf8.encode(jsonEncode(reply)).length <= 2 * 1024 * 1024);
    if (!reset && body['changes'].isNotEmpty) {
      await db.commitSync(old, jsonEncode(data));
    }
    return reply;
  };
}
