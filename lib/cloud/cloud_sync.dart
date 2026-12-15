import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'cloud_vault.dart';

typedef CloudRows = Map<String, CloudMap>;

String rowKey(Map row) => '${row['entity']}:${row['syncId']}';

String fingerprint(CloudMap? row) {
  if (row == null || row['op'] == 'delete') return '-';
  Object? sorted(Object? value) {
    if (value is Map) {
      final keys = value.keys.cast<String>().toList()..sort();
      return {for (final key in keys) key: sorted(value[key])};
    }
    if (value is List) return value.map(sorted).toList();
    return value;
  }

  return sha256
      .convert(utf8.encode(jsonEncode(sorted(row['payload']))))
      .toString();
}

Set<String> photos(Iterable<CloudMap> rows) {
  final hashes = <String>{};
  for (final row in rows) {
    final data = row['payload'];
    if (data is! Map) continue;
    if (data['imageAsset'] is String && data['imageAsset'] != '') {
      hashes.add(data['imageAsset']);
    }
    if (data['imageAssets'] is List) {
      hashes.addAll((data['imageAssets'] as List).cast<String>());
    }
  }
  return hashes;
}

class CloudSnapshot {
  CloudSnapshot(
    this.rows,
    this.baseline, {
    this.pending = const {},
    this.receipts = const [],
  });
  final CloudRows rows;
  final Map<String, String> baseline;
  final Set<String> pending;
  final List<String> receipts;
}

abstract interface class CloudReplica {
  Future<CloudSnapshot> snapshot(String vaultId);
  Future<Uint8List?> photo(String hash);
  Future<void> cachePhoto(String hash, Uint8List bytes);
  Future<void> commit(
    String vaultId,
    CloudSnapshot before,
    CloudRows incoming,
    Map<String, String> baseline,
    Set<String> uploaded,
  );
}

/// Each installation replaces only its own authenticated file. A change
/// observed after a pull always gets a larger logical version. Concurrent
/// writes at the same version converge by comparing the device IDs.
class CloudSync {
  CloudSync(this.replica, this.vault);
  final CloudReplica replica;
  final CloudVault vault;

  Future<void> run({bool create = false}) async {
    final heads = await vault.read(create: create);
    final account = vault.account;
    if (heads.isEmpty && !create) {
      throw const CloudFailure('尚未找到加密数据，请先在第一台设备创建私人云');
    }
    if (heads.isNotEmpty && create && !heads.containsKey(account.device)) {
      throw const CloudFailure('此账号已有私人云，请使用原来的密钥连接');
    }
    final local = await replica.snapshot(account.vaultId);
    final own = CloudMap.from(heads[account.device]?['rows'] ?? {});
    final winners = <String, CloudMap>{};
    final origins = <String, String>{};
    var version = 0;
    for (final head in heads.entries) {
      for (final entry in (head.value['rows'] as Map).entries) {
        final row = CloudMap.from(entry.value);
        final key = rowKey(row);
        if (key != entry.key ||
            row['v'] is! int ||
            !(row['op'] == 'delete' ||
                row['op'] == 'upsert' && row['payload'] is Map)) {
          throw const CloudFailure('云端记录格式异常，已停止同步');
        }
        final v = row['v'] as int;
        if (v > version) version = v;
        final old = winners[key]?['v'] as int? ?? -1;
        if (v > old || v == old && head.key.compareTo(origins[key]!) > 0) {
          winners[key] = row;
          origins[key] = head.key;
        }
      }
    }
    final next = <String, String>{};
    final incoming = <String, CloudMap>{};
    final outbound = <String, CloudMap>{};
    final keys = {...local.rows.keys, ...local.baseline.keys, ...winners.keys};
    for (final key in keys) {
      final row = local.rows[key];
      final current = fingerprint(row);
      final baseline = local.baseline[key];
      final remote = winners[key];
      final remoteHash = fingerprint(remote);
      final changed =
          local.pending.contains(key) ||
          (baseline != null && baseline != current);
      if (changed || remote == null) {
        if (current != remoteHash || remote == null && row != null) {
          final split = key.indexOf(':');
          final write = <String, dynamic>{
            'entity': key.substring(0, split),
            'syncId': key.substring(split + 1),
            'op': current == '-' ? 'delete' : 'upsert',
            if (current != '-') 'payload': row!['payload'],
            'v': version + 1,
          };
          own[key] = outbound[key] = write;
        }
        next[key] = current;
      } else {
        if (current != remoteHash) incoming[key] = remote;
        next[key] = remoteHash;
      }
    }
    final uploaded = photos(outbound.values);
    for (final hash in uploaded) {
      await vault.upload(hash, () => replica.photo(hash));
    }
    if (outbound.isNotEmpty || create && heads.isEmpty) {
      await vault.publish(own);
    }
    final requiredPhotos = photos([
      ...incoming.values,
      if (local.baseline.isEmpty)
        ...winners.entries
            .where((e) => !outbound.containsKey(e.key))
            .map((e) => e.value),
      ...outbound.values,
    ]);
    for (final hash in requiredPhotos) {
      if (await replica.photo(hash) == null) {
        await replica.cachePhoto(hash, await vault.download(hash));
      }
    }
    final confirmed = photos(
      local.pending.map((key) => local.rows[key]).whereType<CloudMap>(),
    );
    await replica.commit(account.vaultId, local, incoming, next, {
      ...uploaded,
      ...confirmed,
    });
  }
}
