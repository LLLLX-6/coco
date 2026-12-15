import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' hide Hmac;
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

String randomCode(int length) {
  final random = Random.secure();
  return base64UrlEncode(List.generate(length, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

class CloudFailure implements Exception {
  const CloudFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class CloudAccount {
  CloudAccount(this.email, this.password, this.key, this.device) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{22}$').hasMatch(device)) {
      throw const CloudFailure('本机标识无效，请重新连接');
    }
    if (email.isEmpty || email.contains(':') || password.isEmpty) {
      throw const CloudFailure('请填写坚果云账号和第三方应用密码');
    }
    if (!RegExp(r'^[a-zA-Z0-9_-]{43}$').hasMatch(key) ||
        base64UrlEncode(base64Url.decode(base64Url.normalize(key))) !=
            '$key=') {
      throw const CloudFailure('请粘贴完整的 43 位 Coco 同步密钥');
    }
  }
  final String email, password, key, device;
  String get vaultId => sha256.convert(utf8.encode('$email|$key')).toString();
  String encode() => jsonEncode([email, password, key, device]);
  factory CloudAccount.decode(String value) {
    final fields = jsonDecode(value) as List;
    return CloudAccount(fields[0], fields[1], fields[2], fields[3]);
  }
}

typedef CloudMap = Map<String, dynamic>;

class CloudVault {
  CloudVault(this.account, this.client);
  final CloudAccount account;
  final http.Client client;
  final _cipher = AesGcm.with256bits();
  late final _key = SecretKey(
    base64Url.decode(base64Url.normalize(account.key)),
  );
  static final _base = Uri.parse('https://dav.jianguoyun.com/dav/CocoSync-v1/');
  static final _deviceName = RegExp(r'^([a-zA-Z0-9_-]{22})\.coco$');
  final _cache = <String, ({String etag, CloudMap data})>{};
  static const maxPhoto = 15 * 1024 * 1024;

  Future<http.Response> _request(
    String method,
    String name, {
    Uint8List? bytes,
    Set<int> allow = const {},
  }) async {
    final request = http.Request(method, _base.resolve(name))
      ..followRedirects = false
      ..headers['Authorization'] =
          'Basic ${base64Encode(utf8.encode('${account.email}:${account.password}'))}';
    if (method == 'PROPFIND') {
      request.headers['Depth'] = '1';
      request.headers['Content-Type'] = 'application/xml; charset=utf-8';
      request.body = '<d:propfind xmlns:d="DAV:"><d:prop><d:getetag/></d:prop></d:propfind>';
    }
    if (bytes != null) {
      request.headers['Content-Type'] = 'application/octet-stream';
      request.bodyBytes = bytes;
    }
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 90));
    final code = response.statusCode;
    if (allow.contains(code) || (code >= 200 && code < 300)) return response;
    if (code == 401 || code == 403) {
      throw const CloudFailure('坚果云拒绝访问，请核对账号和第三方应用密码');
    }
    if (code == 429) throw const CloudFailure('坚果云请求过于频繁，请稍后再试');
    if (code == 507) throw const CloudFailure('坚果云可用空间或流量不足');
    throw CloudFailure('坚果云请求失败（$method · $code），本机修改已保留');
  }

  Future<Uint8List> _seal(String path, List<int> data) async {
    final box = await _cipher.encrypt(
      data,
      secretKey: _key,
      aad: utf8.encode('CocoSync-v1/$path'),
    );
    return box.concatenation();
  }

  Future<Uint8List> _open(String path, Uint8List data) async {
    try {
      final box = SecretBox.fromConcatenation(
        data,
        nonceLength: 12,
        macLength: 16,
      );
      return Uint8List.fromList(
        await _cipher.decrypt(
          box,
          secretKey: _key,
          aad: utf8.encode('CocoSync-v1/$path'),
        ),
      );
    } catch (_) {
      throw const CloudFailure('云端文件校验失败，请核对两端的 Coco 同步密钥');
    }
  }

  Future<Map<String, CloudMap>> read({bool create = false}) async {
    if (create) {
      for (final dir in ['', 'photos/']) {
        await _request('MKCOL', dir, allow: const {405});
      }
    }
    final listing = await _request('PROPFIND', '', allow: const {404});
    if (listing.statusCode == 404) {
      throw const CloudFailure('找不到 CocoSync-v1，请核对账号，首次使用请勾选创建私人云');
    }
    if (listing.statusCode != 207) throw const CloudFailure('无法读取坚果云目录');
    final xml = XmlDocument.parse(utf8.decode(listing.bodyBytes));
    final result = <String, CloudMap>{};
    final files = xml.findAllElements('response', namespace: '*');
    if (files.isEmpty || files.length >= 750) {
      throw const CloudFailure('坚果云目录清单不完整，请检查 CocoSync-v1 文件夹');
    }
    for (final entry in files) {
      String field(String name) =>
          entry
              .findAllElements(name, namespace: '*')
              .firstOrNull
              ?.innerText
              .trim() ??
          '';
      final name = Uri.parse(field('href')).pathSegments.lastOrNull ?? '';
      final id = _deviceName.firstMatch(name)?.group(1);
      if (id == null) continue;
      final etag = field('getetag');
      final cached = _cache[id];
      if (etag.isNotEmpty && cached != null && cached.etag == etag) {
        result[id] = cached.data;
        continue;
      }
      final data = await _open(name, (await _request('GET', name)).bodyBytes);
      final head = jsonDecode(utf8.decode(gzip.decode(data))) as CloudMap;
      if (head['version'] != 1 ||
          head['device'] != id ||
          head['rows'] is! Map) {
        throw const CloudFailure('云端数据版本不兼容，请更新 Coco');
      }
      result[id] = head;
      _cache[id] = (etag: etag, data: head);
    }
    return result;
  }

  Future<void> publish(CloudMap rows) async {
    final name = '${account.device}.coco';
    final data = gzip.encode(
      utf8.encode(
        jsonEncode({'version': 1, 'device': account.device, 'rows': rows}),
      ),
    );
    await _request('PUT', name, bytes: await _seal(name, data));
    _cache.remove(account.device);
    final saved = await _open(name, (await _request('GET', name)).bodyBytes);
    if (sha256.convert(saved) != sha256.convert(data)) {
      throw const CloudFailure('远端内容有变化，将在下次同步重新合并');
    }
  }

  String _photoName(String hash) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const CloudFailure('图片标识无效，请检查本机图片');
    }
    final digest = Hmac(
      sha256,
      utf8.encode(account.key),
    ).convert(utf8.encode(hash));
    return 'photos/$digest.coco';
  }

  Future<void> upload(String hash, Future<Uint8List?> Function() load) async {
    final name = _photoName(hash);
    if ((await _request('HEAD', name, allow: const {404})).statusCode != 404) {
      return;
    }
    final bytes = await load();
    if (bytes == null ||
        bytes.length > maxPhoto ||
        sha256.convert(bytes).toString() != hash) {
      throw const CloudFailure('本机缺少完整照片，请先在原设备完成云同步，或重新选择照片');
    }
    await _request('PUT', name, bytes: await _seal(name, bytes));
  }

  Future<Uint8List> download(String hash) async {
    final name = _photoName(hash);
    final bytes = await _open(name, (await _request('GET', name)).bodyBytes);
    if (bytes.length > maxPhoto || sha256.convert(bytes).toString() != hash) {
      throw const CloudFailure('下载的图片校验失败');
    }
    return bytes;
  }
}
