import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:learning_core/learning_core.dart';

abstract interface class LocalLog implements AttemptLog, SyncStorage {
  Future<String?> catalog();
  Future<void> commitCatalog(String? expected, String replacement);
  Future<Transfer> snapshot();
  Future<void> replace(Transfer data, String expected);
}

class Restore {
  final LocalLog _log;
  final Uint8List backup;
  final int removed, conflicts;
  final Uint8List _replacement;
  final String _expected;
  Restore._(
    this._log,
    this.backup,
    this.removed,
    this.conflicts,
    this._replacement,
    this._expected,
  );

  static Future<Restore> preview(LocalLog log, List<int> bytes) async {
    final before = await log.snapshot();
    final backup = before.encode(includeAudio: true);
    final data = await Transfer.read(bytes);
    final incoming = {for (final e in data.events) e.id: jsonEncode(e)};
    int removed = 0, conflicts = 0;
    for (final e in before.events) {
      if (!incoming.containsKey(e.id)) {
        removed++;
      } else if (incoming[e.id] != jsonEncode(e)) {
        conflicts++;
      }
    }
    return Restore._(
      log,
      backup,
      removed,
      conflicts,
      data.encode(includeAudio: true),
      before.fingerprint,
    );
  }

  /// Caller must persist backup and obtain consent before a destructive restore.
  Future<void> apply() async {
    if ((await Transfer.read(backup)).fingerprint != _expected) {
      throw LogConflict();
    }
    await _log.replace(await Transfer.read(_replacement), _expected);
  }
}

class Transfer {
  static const limit = 32 * 1024 * 1024;
  static final _voice = RegExp(r'^[a-zA-Z0-9_-]{1,100}$');
  final List<SessionPlan> sessions;
  final List<StudyEvent> events;
  final Map<String, dynamic> settings;
  final List<Map<String, dynamic>> notes;
  final Map<String, List<int>> audio;
  Transfer(
    this.sessions,
    this.events, {
    this.settings = const {},
    this.notes = const [],
    this.audio = const {},
  });
  String get fingerprint => sha256
      .convert(utf8.encode(jsonEncode([ordered, events, extra])))
      .toString();
  List<SessionPlan> get ordered =>
      [...sessions]..sort((a, b) => a.id.compareTo(b.id));
  String get extra => jsonEncode([
    settings,
    notes,
    {for (final e in audio.entries) e.key: base64Encode(e.value)},
  ]);
  factory Transfer.restore(
    List<SessionPlan> plans,
    List<StudyEvent> events,
    String? extra,
  ) {
    if (extra == null) return Transfer(plans, events);
    final d = jsonDecode(extra);
    return Transfer(
      plans,
      events,
      settings: d[0],
      notes: List<Map<String, dynamic>>.from(d[1]),
      audio: {for (final k in d[2].keys) k: base64Decode(d[2][k])},
    );
  }
  List<List<Object>> get packs {
    final refs = <String, List<Object>>{};
    for (final p in sessions) {
      for (final i in p.items) {
        final ref = [i.pack, i.revision];
        refs[jsonEncode(ref)] = ref;
      }
    }
    return [for (final k in refs.keys.toList()..sort()) refs[k]!];
  }

  Uint8List encode({bool includeAudio = false}) {
    List<int> lines(Iterable rows) =>
        utf8.encode(rows.map((e) => '${jsonEncode(e)}\n').join());
    final files = <String, List<int>>{
      'sessions.json': utf8.encode(jsonEncode(ordered)),
      'events.jsonl': lines(events),
      'annotations.jsonl': lines(notes),
      'settings.json': utf8.encode(jsonEncode(settings)),
      'packs.json': utf8.encode(jsonEncode(packs)),
    };
    if (includeAudio) {
      for (final id in audio.keys.toList()..sort()) {
        if (!_voice.hasMatch(id)) throw const FormatException('voice id');
        files['audio/$id'] = audio[id]!;
      }
    }
    files['manifest.json'] = utf8.encode(
      jsonEncode({
        'version': 2,
        'events': events.length,
        'sessions': sessions.length,
        'notes': notes.length,
        'files': {
          for (final e in files.entries)
            e.key: sha256.convert(e.value).toString(),
        },
      }),
    );
    if (files.length > 512 ||
        files.values.fold<int>(0, (n, b) => n + b.length) > limit) {
      throw StorageQuota();
    }
    final archive = Archive();
    for (final f in files.entries) {
      archive.addFile(
        ArchiveFile.bytes(f.key, f.value)
          ..compression = CompressionType.none
          ..lastModTime = 946684800,
      );
    }
    final bytes = ZipEncoder().encode(archive);
    if (bytes.length > limit) throw StorageQuota();
    return Uint8List.fromList(bytes);
  }

  static Future<Transfer> read(List<int> bytes) async {
    try {
      if (bytes.length > limit || bytes.length < 22) {
        throw const FormatException();
      }
      final dir = ZipDirectory()..read(InputMemoryStream(bytes));
      if (dir.fileHeaders.length > 512 ||
          dir.fileHeaders.any(
            (f) =>
                f.compressionMethod != 0 ||
                f.compressedSize != f.uncompressedSize,
          ) ||
          dir.fileHeaders.fold<int>(0, (n, f) => n + f.uncompressedSize) >
              limit) {
        throw const FormatException();
      }
      final files = <String, List<int>>{};
      final archive = ZipDecoder().decodeBytes(
        bytes,
        verify: true,
        throwOnError: true,
      );
      for (final f in archive.files) {
        if (!f.isFile || f.isSymbolicLink || files.containsKey(f.name)) {
          throw const FormatException();
        }
        files[f.name] = f.content;
      }
      if (files.length != dir.fileHeaders.length) throw const FormatException();
      String text(String name) => utf8.decode(files.remove(name)!);
      final m = jsonDecode(text('manifest.json'));
      if (m['version'] is! int ||
          ![1, 2].contains(m['version']) ||
          m['files'].length != files.length) {
        throw const FormatException();
      }
      for (final e in files.entries) {
        if (m['files'][e.key] != sha256.convert(e.value).toString()) {
          throw const FormatException();
        }
      }
      final plans = <SessionPlan>[
        for (final j in jsonDecode(text('sessions.json')))
          SessionPlan.fromJson(j),
      ];
      final events = [
        for (final s in const LineSplitter().convert(text('events.jsonl')))
          StudyEvent.fromJson(jsonDecode(s)),
      ];
      final notes = <Map<String, dynamic>>[
        if (m['version'] == 2)
          for (final s in const LineSplitter().convert(
            text('annotations.jsonl'),
          ))
            jsonDecode(s),
      ];
      if (plans.length != m['sessions'] ||
          events.length != m['events'] ||
          notes.length != (m['notes'] ?? 0)) {
        throw const FormatException();
      }
      final settings = jsonDecode(text('settings.json'));
      final packs = jsonDecode(text('packs.json'));
      final audio = <String, List<int>>{};
      for (final file in files.entries) {
        if (!file.key.startsWith('audio/') ||
            !_voice.hasMatch(file.key.substring(6))) {
          throw const FormatException();
        }
        audio[file.key.substring(6)] = file.value;
      }
      final result = Transfer(
        plans,
        events,
        settings: settings,
        notes: notes,
        audio: audio,
      );
      if (jsonEncode(result.packs) != jsonEncode(packs)) {
        throw const FormatException();
      }
      final trial = MemoryLog();
      for (final p in plans) {
        await trial.begin(p);
      }
      if ((await trial.plans()).length != plans.length) {
        throw const FormatException();
      }
      for (final e in events) {
        if (!await trial.appendOnce(e)) throw const FormatException();
      }
      return result;
    } catch (_) {
      throw const FormatException('Invalid or incompatible LISAN archive');
    }
  }
}
