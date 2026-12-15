import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:sembast/blob.dart';
import 'package:sembast/sembast.dart';

import '../cloud/cloud_sync.dart';
import '../cloud/cloud_vault.dart';
import 'mobile_database_io.dart'
    if (dart.library.js_interop) 'mobile_database_web.dart';

typedef AssistantRow = ({
  String entity,
  String? id,
  Map<String, dynamic>? expected,
  Map<String, dynamic> payload,
});

class MobilePendingItem {
  const MobilePendingItem({
    required this.kind,
    required this.label,
    required this.detail,
  });

  final String kind;
  final String label;
  final String detail;
}

class MobileLocalStore implements CloudReplica {
  MobileLocalStore._(this.db);

  MobileLocalStore.forTesting(this.db);

  final Database db;
  final StoreRef<String, Map<String, Object?>> _records = stringMapStoreFactory
      .store('records');
  final StoreRef<String, Map<String, Object?>> _mutations =
      stringMapStoreFactory.store('mutations');
  final StoreRef<String, Map<String, Object?>> _assets = stringMapStoreFactory
      .store('assets');
  final StoreRef<String, Object?> _meta = StoreRef<String, Object?>('meta');

  static Future<MobileLocalStore> open() async {
    final db = await openMobileDatabase();
    return MobileLocalStore._(db);
  }

  @override
  Future<CloudSnapshot> snapshot(String vaultId) => db.transaction((txn) async {
    final records = await _records.find(txn);
    final mutations = await _mutations.find(txn);
    final rows = <String, CloudMap>{
      for (final record in records) record.key: CloudMap.from(record.value),
    };
    for (final mutation in mutations) {
      final key = rowKey(mutation.value);
      if (!rows.containsKey(key) && mutation.value['op'] == 'delete') {
        rows[key] = CloudMap.from(mutation.value);
      }
    }
    final baseline = await _meta.record('cloud:$vaultId').get(txn);
    return CloudSnapshot(
      rows,
      Map<String, String>.from(baseline as Map? ?? {}),
      pending: mutations.map((e) => rowKey(e.value)).toSet(),
      receipts: mutations.map((e) => e.key).toList(),
    );
  });

  @override
  Future<Uint8List?> photo(String hash) => assetBytes(hash);

  @override
  Future<void> cachePhoto(String hash, Uint8List bytes) async {
    if (!await cacheRemoteAsset(hash, bytes)) {
      throw const CloudFailure('图片校验失败');
    }
  }

  @override
  Future<void> commit(
    String vaultId,
    CloudSnapshot before,
    CloudRows incoming,
    Map<String, String> baseline,
    Set<String> uploaded,
  ) => db.transaction((txn) async {
    final accepted = before.receipts.toSet();
    final pending = await _mutations.find(txn);
    final newer = <String>{};
    for (final item in pending) {
      if (accepted.contains(item.key)) {
        await _mutations.record(item.key).delete(txn);
      } else {
        newer.add(rowKey(item.value));
      }
    }
    for (final entry in incoming.entries) {
      if (newer.contains(entry.key)) continue;
      final row = entry.value;
      if (row['op'] == 'delete') {
        await _records.record(entry.key).delete(txn);
      } else {
        await _records.record(entry.key).put(txn, {
          'syncId': row['syncId'],
          'entity': row['entity'],
          'payload': row['payload'],
        });
      }
    }
    for (final hash in uploaded) {
      final ref = _assets.record(hash);
      final current = await ref.get(txn);
      if (current != null) await ref.put(txn, {...current, 'uploaded': true});
    }
    await _meta.record('cloud:$vaultId').put(txn, baseline);
    await _meta
        .record('lastSyncAt')
        .put(txn, DateTime.now().toUtc().toIso8601String());
  });

  Future<String?> get serverOrigin async =>
      (await _meta.record('serverOrigin').get(db)) as String?;
  Future<bool> get localOnly async =>
      await _meta.record('localOnly').get(db) == true;

  Future<void> setLocalOnly(bool enabled) =>
      _meta.record('localOnly').put(db, enabled);

  Future<String?> get token async =>
      (await _meta.record('token').get(db))?.toString();
  Future<String?> get deviceId async =>
      (await _meta.record('deviceId').get(db))?.toString();
  Future<int> get revision async =>
      (await _meta.record('revision').get(db) as num?)?.toInt() ?? 0;
  Future<String?> get lastSyncAt async =>
      (await _meta.record('lastSyncAt').get(db))?.toString();
  Future<Map<String, String>> rhythm() async {
    final saved = await _meta.record('rhythm').get(db);
    return saved is Map
        ? Map<String, String>.from(saved)
        : {
            '高效时段': '19:30–22:00',
            '作息底线': '23:30 后不排高强度学习',
            '默认缓冲': '任务间留 10–15 分钟，饭后留 30 分钟',
          };
  }

  Future<void> saveRhythm(Map<String, String> values) =>
      _meta.record('rhythm').put(db, values);
  Future<List<Map<String, dynamic>>> focusLog() async {
    final saved = await _meta.record('focusLog').get(db);
    return [
      if (saved is List)
        for (final e in saved) Map<String, dynamic>.from(e as Map),
    ];
  }

  Future<void> logFocus(int minutes) async {
    final rows = await focusLog();
    await _meta.record('focusLog').put(db, [
      {
        'minutes': minutes,
        'start': DateTime.now()
            .subtract(Duration(minutes: minutes))
            .toIso8601String(),
      },
      ...rows.take(499),
    ]);
  }

  Future<String> get themeModeName async =>
      (await _meta.record('themeMode').get(db))?.toString() ?? 'system';

  Future<void> setThemeModeName(String value) async {
    if (!const {'system', 'light', 'dark'}.contains(value)) {
      throw ArgumentError.value(value, 'value', '无效的外观模式');
    }
    await _meta.record('themeMode').put(db, value);
  }

  Future<Map<String, dynamic>?> journalDraft(String key) async {
    final value = await _meta.record('journalDraft:$key').get(db);
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  Future<void> saveJournalDraft(String key, Map<String, dynamic> draft) =>
      _meta.record('journalDraft:$key').put(db, draft);

  Future<void> removeJournalDraft(String key) =>
      _meta.record('journalDraft:$key').delete(db);

  Future<List<Map<String, dynamic>>> journalVersions(String key) async {
    final value = await _meta.record('journalVersions:$key').get(db);
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> addJournalVersion(
    String key,
    Map<String, dynamic> version,
  ) async {
    final versions = await journalVersions(key);
    if (versions.isNotEmpty &&
        versions.last['layout'] == version['layout'] &&
        versions.last['title'] == version['title']) {
      return;
    }
    versions.add(version);
    if (versions.length > 8) versions.removeRange(0, versions.length - 8);
    await _meta.record('journalVersions:$key').put(db, versions);
  }

  Future<void> savePairing({
    required String token,
    required String deviceId,
    required int revision,
    String? serverOrigin,
  }) async {
    await db.transaction((txn) async {
      if (serverOrigin != null) {
        await _meta.record('serverOrigin').put(txn, serverOrigin);
      }
      await _meta.record('localOnly').delete(txn);
      await _meta.record('token').put(txn, token);
      await _meta.record('deviceId').put(txn, deviceId);
      await _meta.record('revision').put(txn, revision);
    });
  }

  Future<void> clearPairing() async {
    await db.transaction((txn) async {
      await _meta.record('token').delete(txn);
      await _meta.record('deviceId').delete(txn);
      await _meta.record('revision').put(txn, 0);
    });
  }

  Future<List<Map<String, dynamic>>> records(String entity) async {
    final snapshots = await _records.find(
      db,
      finder: Finder(filter: Filter.equals('entity', entity)),
    );
    return snapshots
        .map((item) => Map<String, dynamic>.from(item.value))
        .toList();
  }

  Future<List<AssistantRow>> saveAssistantRows(
    List<AssistantRow> rows, {
    void Function(List<Map<String, dynamic>>)? validate,
  }) async {
    final inverse = <AssistantRow>[];
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      if (validate != null) {
        final snapshot = await _records.find(
          txn,
          finder: Finder(filter: Filter.equals('entity', 'schedule')),
        );
        validate(
          snapshot.map((s) => Map<String, dynamic>.from(s.value)).toList(),
        );
      }
      for (final row in rows) {
        final id = row.id ?? _randomId();
        final record = _records.record('${row.entity}:$id');
        if (row.id != null) {
          final old = await record.get(txn);
          if (jsonEncode(old?['payload']) != jsonEncode(row.expected)) {
            throw StateError('日程已修改，请重新排期');
          }
        }
        final data = {
          'entity': row.entity,
          'syncId': id,
          'payload': row.payload,
        };
        inverse.add((
          entity: row.entity,
          id: id,
          expected: row.payload.isEmpty ? null : row.payload,
          payload: row.expected ?? <String, dynamic>{},
        ));
        if (row.payload.isEmpty) {
          await record.delete(txn);
        } else {
          await record.put(txn, {...data, 'localUpdatedAt': now});
        }
        final mutationId = _randomId();
        await _mutations.record(mutationId).put(txn, {
          ...data,
          'mutationId': mutationId,
          'op': row.payload.isEmpty ? 'delete' : 'upsert',
          'createdAt': now,
        });
      }
    });
    return inverse;
  }

  Future<void> upsert(
    String entity,
    Map<String, dynamic> payload, {
    String? syncId,
  }) async {
    final id = syncId ?? _randomId();
    final mutationId = _randomId();
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await _records.record('$entity:$id').put(txn, {
        'entity': entity,
        'syncId': id,
        'payload': payload,
        'localUpdatedAt': now,
      });
      await _mutations.record(mutationId).put(txn, {
        'mutationId': mutationId,
        'op': 'upsert',
        'entity': entity,
        'syncId': id,
        'payload': payload,
        'createdAt': now,
      });
    });
  }

  /// Queue a confirmed course import atomically, even while offline.
  Future<void> upsertManySchedules(List<Map<String, dynamic>> payloads) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      for (final payload in payloads) {
        final id = _randomId();
        final mutationId = _randomId();
        await _records.record('schedule:$id').put(txn, {
          'entity': 'schedule',
          'syncId': id,
          'payload': payload,
          'localUpdatedAt': now,
        });
        await _mutations.record(mutationId).put(txn, {
          'mutationId': mutationId,
          'op': 'upsert',
          'entity': 'schedule',
          'syncId': id,
          'payload': payload,
          'createdAt': now,
        });
      }
    });
  }

  Future<void> delete(String entity, String syncId) async {
    final mutationId = _randomId();
    await db.transaction((txn) async {
      await _records.record('$entity:$syncId').delete(txn);
      await _mutations.record(mutationId).put(txn, {
        'mutationId': mutationId,
        'op': 'delete',
        'entity': entity,
        'syncId': syncId,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  Future<List<Map<String, dynamic>>> pendingMutations() async {
    final snapshots = await _mutations.find(
      db,
      finder: Finder(sortOrders: [SortOrder('createdAt')]),
    );
    return snapshots
        .map((item) => Map<String, dynamic>.from(item.value))
        .toList();
  }

  Future<int> pendingCount() async =>
      await _mutations.count(db) +
      await _assets.count(db, filter: Filter.equals('uploaded', false));

  Future<List<MobilePendingItem>> pendingDiagnostics() async {
    final mutations = await pendingMutations();
    final assets = await _assets.find(
      db,
      finder: Finder(filter: Filter.equals('uploaded', false)),
    );
    final result = <MobilePendingItem>[];
    for (final asset in assets) {
      final hash = asset.key;
      final linked = mutations.where((mutation) {
        final payload = mutation['payload'];
        if (payload is! Map) return false;
        return payload['imageAsset'] == hash ||
            (payload['imageAssets'] is List &&
                (payload['imageAssets'] as List).contains(hash));
      }).firstOrNull;
      final entity = linked?['entity']?.toString();
      result.add(
        MobilePendingItem(
          kind: 'asset',
          label: switch (entity) {
            'diet' => '饮食照片',
            'inbox' => '收集箱照片',
            _ => '手账照片',
          },
          detail: '图片 ${hash.substring(0, 8)} · 等待上传',
        ),
      );
    }
    for (final mutation in mutations) {
      final entity = mutation['entity']?.toString() ?? '';
      final payload = mutation['payload'];
      final map = payload is Map ? payload : const <String, dynamic>{};
      final category = switch (entity) {
        'schedule' => '日程',
        'review' => '复习',
        'workout' || 'workoutPlan' => '训练',
        'diet' => '饮食',
        'journal' => '手账',
        'chat' => '对话',
        'preferences' => '设置',
        'inbox' => '收集箱',
        _ => '记录',
      };
      final name = (map['title'] ?? map['text'])?.toString().trim() ?? '';
      result.add(
        MobilePendingItem(
          kind: 'record',
          label: name.isEmpty ? category : '$category · $name',
          detail: mutation['op'] == 'delete' ? '等待删除同步' : '等待修改同步',
        ),
      );
    }
    return result;
  }

  Future<void> removeAccepted(Iterable<String> mutationIds) async {
    await db.transaction((txn) async {
      for (final id in mutationIds) {
        await _mutations.record(id).delete(txn);
      }
    });
  }

  Future<void> applyPull(Map<String, dynamic> response) async {
    final changes = response['changes'] as List? ?? const [];
    await db.transaction((txn) async {
      // A pull may race with an edit (or be a full reset after a long offline
      // period). Pending local mutations remain authoritative until pushed.
      final pending = await _mutations.find(
        txn,
        finder: Finder(sortOrders: [SortOrder('createdAt')]),
      );
      final localEdits = <String, Map<String, Object?>>{
        for (final item in pending)
          '${item.value['entity']}:${item.value['syncId']}': item.value,
      };
      if (response['reset'] == true) await _records.delete(txn);
      for (final raw in changes) {
        if (raw is! Map) continue;
        final change = Map<String, dynamic>.from(raw);
        final entity = change['entity']?.toString() ?? '';
        final syncId = change['syncId']?.toString() ?? '';
        if (entity.isEmpty || syncId.isEmpty) continue;
        final key = '$entity:$syncId';
        if (localEdits.containsKey(key)) continue;
        if (change['op'] == 'delete') {
          await _records.record(key).delete(txn);
        } else if (change['payload'] is Map) {
          await _records.record(key).put(txn, {
            'entity': entity,
            'syncId': syncId,
            'revision': change['revision'],
            'payload': Map<String, dynamic>.from(change['payload'] as Map),
          });
        }
      }
      if (response['reset'] == true) {
        for (final entry in localEdits.entries) {
          final mutation = entry.value;
          if (mutation['op'] != 'upsert' || mutation['payload'] is! Map) {
            continue;
          }
          await _records.record(entry.key).put(txn, {
            'entity': mutation['entity'],
            'syncId': mutation['syncId'],
            'payload': mutation['payload'],
            'localUpdatedAt': mutation['createdAt'],
          });
        }
      }
      await _meta
          .record('revision')
          .put(txn, (response['cursor'] as num?)?.toInt() ?? 0);
      await _meta
          .record('lastSyncAt')
          .put(txn, DateTime.now().toUtc().toIso8601String());
    });
  }

  Future<String> saveAsset(Uint8List bytes) async {
    final hash = sha256.convert(bytes).toString();
    await _assets.record(hash).put(db, {
      'hash': hash,
      'bytes': kIsWeb ? bytes : Blob(bytes),
      'uploaded': false,
    });
    return hash;
  }

  Future<bool> cacheRemoteAsset(String hash, Uint8List bytes) async {
    if (sha256.convert(bytes).toString() != hash) return false;
    await _assets.record(hash).put(db, {
      'hash': hash,
      'bytes': kIsWeb ? bytes : Blob(bytes),
      'uploaded': true,
    });
    return true;
  }

  Future<List<Map<String, dynamic>>> pendingAssets() async {
    final snapshots = await _assets.find(
      db,
      finder: Finder(filter: Filter.equals('uploaded', false)),
    );
    final result = <Map<String, dynamic>>[];
    for (final item in snapshots) {
      final bytes = _decodeAssetBytes(item.value['bytes']);
      if (bytes == null) {
        throw StateError('手机缓存中的照片无法读取，请重新选择照片');
      }
      result.add({...item.value, 'hash': item.key, 'bytes': bytes});
    }
    return result;
  }

  Future<List<String>> cachedAssetHashes() async {
    final snapshots = await _assets.find(db);
    return snapshots.map((item) => item.key).toList();
  }

  Future<void> markAssetUploaded(String hash) async {
    final current = await _assets.record(hash).get(db);
    if (current == null) return;
    await _assets.record(hash).put(db, {...current, 'uploaded': true});
  }

  Future<void> markAssetPending(String hash) async {
    final current = await _assets.record(hash).get(db);
    if (current == null || current['uploaded'] == false) return;
    await _assets.record(hash).put(db, {...current, 'uploaded': false});
  }

  Future<Uint8List?> assetBytes(String hash) async {
    final value = await _assets.record(hash).get(db);
    return _decodeAssetBytes(value?['bytes']);
  }

  static Uint8List? _decodeAssetBytes(Object? bytes) {
    if (bytes is Blob) return bytes.bytes;
    if (bytes is Uint8List) return bytes;
    if (bytes is List) {
      if (bytes.any((value) => value is! int || value < 0 || value > 255)) {
        return null;
      }
      return Uint8List.fromList(bytes.cast<int>());
    }
    return null;
  }

  static String _randomId() {
    final random = Random.secure();
    final values = List<int>.generate(18, (_) => random.nextInt(256));
    return base64UrlEncode(values).replaceAll('=', '');
  }
}
