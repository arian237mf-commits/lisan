import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:learning_core/learning_core.dart';
import 'transfer.dart';

enum AssetKind { text, audio, translation, font, data, model }

enum AssetUse { display, store, extract, transform, distribute, train }

enum PackFailure implements Exception {
  cancelled,
  invalid,
  unavailable,
  denied,
  conflict,
  quota,
}

typedef _Row = Map<String, dynamic>;

/// The caller supplies the digest from a trusted catalog, never from the payload.
/// Only one compare-and-swap publishes a complete, verified staging buffer.
class PackStore {
  final LocalLog log;
  final DateTime Function() now;
  PackStore(this.log, this.now);

  _Row _decode(String? raw) => raw == null
      ? {
          'active': <String, dynamic>{},
          'previous': <String, dynamic>{},
          'versions': <String, dynamic>{},
          'recalls': [],
        }
      : jsonDecode(raw);
  Future<void> _change(void Function(_Row) update) async {
    final old = await log.catalog();
    final data = _decode(old);
    update(data);
    final replacement = jsonEncode(data);
    if (utf8.encode(replacement).length > 64 * 1024 * 1024) {
      throw PackFailure.quota;
    }
    try {
      await log.commitCatalog(old, replacement);
    } on LogConflict {
      throw PackFailure.conflict;
    }
  }

  Future<int?> active(String id) async =>
      _decode(await log.catalog())['active'][id];
  String _key(String id, int rev) => jsonEncode([id, rev]);
  _Row _version(_Row data, String id, int rev) {
    final v = data['versions'][_key(id, rev)];
    if (v == null || v['removed'] == true) throw PackFailure.unavailable;
    return v;
  }

  void _authorize(_Row asset, AssetUse use) {
    if (asset['rights'][use.name]['state'] != 'allow' ||
        asset['status'] == 'withdrawn' ||
        (asset['expires'] != null &&
            !DateTime.parse(asset['expires']).toUtc().isAfter(now().toUtc()))) {
      throw PackFailure.denied;
    }
  }

  void _validate(_Row pack) {
    if (pack['format'] != 1 ||
        pack['revision'] is! int ||
        pack['revision'] < 1 ||
        pack['id'] is! String ||
        pack['id'].trim().isEmpty ||
        pack['assets'] is! List ||
        pack['assets'].isEmpty ||
        pack['requires'] is! List) {
      throw PackFailure.invalid;
    }
    final seen = <String>{};
    for (final asset in pack['assets']) {
      for (final key
          in 'id kind edition work author editor locator url register language script received holder permission scope credit consent review reviewer disputes status'
              .split(' ')) {
        if (asset[key] is! String || asset[key].trim().isEmpty) {
          throw PackFailure.invalid;
        }
      }
      if (!seen.add(asset['id']) ||
          !Uri.parse(asset['url']).hasScheme ||
          DateTime.tryParse(asset['received']) == null) {
        throw PackFailure.invalid;
      }
      AssetKind.values.byName(asset['kind']);
      for (final use in AssetUse.values) {
        final row = asset['rights'][use.name];
        if (![
              'allow',
              'deny',
              'unknown',
              'irrelevant',
            ].contains(row['state']) ||
            row['reason'] is! String ||
            row['reason'].trim().isEmpty) {
          throw PackFailure.invalid;
        }
      }
      _authorize(asset, AssetUse.store);
      _authorize(asset, AssetUse.display);
      final bytes = base64Decode(asset['data']);
      if (bytes.isEmpty ||
          sha256.convert(bytes).toString() != asset['digest']) {
        throw PackFailure.invalid;
      }
    }
  }

  Future<void> install(
    Stream<List<int>> chunks, {
    required int size,
    required String digest,
    required bool Function() cancelled,
  }) async {
    if (size <= 0 || size > Transfer.limit) throw PackFailure.quota;
    final stage = BytesBuilder();
    try {
      await for (final chunk in chunks) {
        if (cancelled()) throw PackFailure.cancelled;
        if (stage.length + chunk.length > size) throw PackFailure.invalid;
        stage.add(chunk);
      }
      if (cancelled()) throw PackFailure.cancelled;
      final raw = stage.takeBytes();
      if (raw.length != size || sha256.convert(raw).toString() != digest) {
        throw PackFailure.invalid;
      }
      final _Row pack = jsonDecode(utf8.decode(raw));
      _validate(pack);
      final String id = pack['id'];
      final int rev = pack['revision'];
      await _change((data) {
        for (final ref in pack['requires']) {
          if (ref['id'] == id ||
              ref['revision'] is! int ||
              data['active'][ref['id']] != ref['revision']) {
            throw PackFailure.unavailable;
          }
        }
        final k = _key(id, rev);
        final current = data['active'][id];
        if (data['versions'][k] != null || current != null && current >= rev) {
          throw PackFailure.conflict;
        }
        data['versions'][k] = {
          'manifest': pack,
          'digest': digest,
          'installed': now().toUtc().toIso8601String(),
        };
        data['previous'][id] = current;
        data['active'][id] = rev;
        if (cancelled()) throw PackFailure.cancelled;
      });
    } on PackFailure {
      rethrow;
    } on StorageQuota {
      throw PackFailure.quota;
    } catch (_) {
      throw PackFailure.invalid;
    }
  }

  Future<Uint8List> read(
    String id,
    int revision,
    String assetId,
    AssetUse use,
  ) async {
    final v = _version(_decode(await log.catalog()), id, revision);
    final _Row? asset = (v['manifest']['assets'] as List)
        .where((a) => a['id'] == assetId)
        .firstOrNull;
    if (asset == null) throw PackFailure.unavailable;
    _authorize(asset, use);
    final bytes = base64Decode(asset['data']);
    if (sha256.convert(bytes).toString() != asset['digest']) {
      throw PackFailure.invalid;
    }
    return bytes;
  }

  Future<void> rollback(String id) => _change((data) {
    final rev = data['previous'][id];
    if (rev == null) throw PackFailure.unavailable;
    final pack = _version(data, id, rev)['manifest'];
    _validate(pack);
    for (final ref in pack['requires']) {
      if (data['active'][ref['id']] != ref['revision']) {
        throw PackFailure.unavailable;
      }
    }
    data['previous'][id] = data['active'][id];
    data['active'][id] = rev;
  });
  Future<void> recall(String id, int rev, String item, String reason) =>
      _change((data) {
        _version(data, id, rev);
        if (item.trim().isEmpty || reason.trim().isEmpty) {
          throw PackFailure.invalid;
        }
        data['recalls'].add({
          'pack': id,
          'revision': rev,
          'item': item,
          'reason': reason,
          'utc': now().toUtc().toIso8601String(),
        });
      });
  Future<List<Map<String, dynamic>>> recalls() async =>
      List<Map<String, dynamic>>.from(_decode(await log.catalog())['recalls']);
  Future<Map<String, EvidenceFlag>> invalidations() async {
    final recalled = {
      for (final r in await recalls()) (r['pack'], r['revision'], r['item']),
    };
    return {
      for (final e in await log.history())
        if (e.item != null &&
            recalled.contains((e.item!.pack, e.item!.revision, e.item!.id)))
          e.id: EvidenceFlag.invalidKey,
    };
  }

  Future<void> remove(String id, int rev) => _change((data) {
    final v = _version(data, id, rev);
    data['versions'][_key(id, rev)] = {'digest': v['digest'], 'removed': true};
    if (data['active'][id] == rev) data['active'].remove(id);
    if (data['previous'][id] == rev) data['previous'].remove(id);
  });
}
