import '../features/ai_agent/workflow.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../cloud/cloud_controller.dart';
import 'mobile_connectivity.dart';
import 'mobile_local_store.dart';
import 'mobile_pairing.dart';

import '../cloud/cloud_vault.dart' show randomCode;

import 'package:intl/intl.dart';

import '../ai/timetable_models.dart';
import 'schedule_view_model.dart';
part 'mobile_ai.dart';

enum MobileConnectionState {
  starting,
  pairedOffline,
  syncing,
  online,
  unpaired,
}

class MobileAgentProposal {
  const MobileAgentProposal({
    required this.id,
    this.extra = const {},
    required this.reply,
    required this.actions,
    required this.sessionId,
  });
  final String id;
  final Data extra;
  final String reply;
  final List<Map<String, dynamic>> actions;
  final String sessionId;
}

class MobileApiException implements Exception {
  const MobileApiException(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;

  @override
  String toString() => message;
}

class PendingChat {
  PendingChat(this.text, this.session);
  final trace = AgentTrace();
  final String text, session;
  late final Future<MobileAgentProposal?> result;
  String? error, reply;
  bool completed = false;
}

class MobileSyncController extends ChangeNotifier {
  MobileSyncController._(this.store, this._baseUrl) {
    cloud.addListener(_cloudChanged);
  }

  final _client = http.Client();
  late _PhoneAI _ai = _PhoneAI(store, _client);
  bool get directAI => _ai.configured;
  String? get keyError => _ai.error;
  bool get canUseAI =>
      directAI ||
      (kIsWeb && hasDesktop && connection == MobileConnectionState.online);
  String get aiHint => kIsWeb ? '网页版需要连接电脑' : '请在设置 → Coco AI 配置 DeepSeek';
  Future<void> configureAI(String key) async {
    await _ai.configure(key);
    if (!_disposed) notifyListeners();
  }

  @visibleForTesting
  void testAI(http.Client client) {
    _ai = _PhoneAI(store, client).._key = 'test';
  }

  late final cloud = CloudController(store);
  bool get hasDesktop => !localOnly && baseUrl.isNotEmpty;
  bool _wasCloud = false;
  bool _disposed = false;

  void _cloudChanged() {
    if (cloud.enabled) {
      _wasCloud = true;
      error = cloud.error;
      syncPhase = cloud.busy
          ? '正在同步私人云'
          : error == null
          ? '私人云已同步'
          : '私人云同步中断';
      connection = cloud.busy
          ? MobileConnectionState.syncing
          : error == null
          ? MobileConnectionState.online
          : MobileConnectionState.pairedOffline;
      if (!cloud.busy) unawaited(_refreshCloudCounts());
    } else if (_wasCloud) {
      _wasCloud = false;
      connection = MobileConnectionState.pairedOffline;
      syncPhase = '已断开私人云';
      error = null;
    }
    notifyListeners();
  }

  Future<void> _refreshCloudCounts() async {
    pending = await store.pendingCount();
    lastSyncAt = await store.lastSyncAt;
    if (!_disposed) notifyListeners();
  }

  void _afterEdit() {
    if (cloud.enabled) {
      cloud.schedule();
    } else {
      unawaited(sync());
    }
  }

  @visibleForTesting
  factory MobileSyncController.forTesting(
    MobileLocalStore store, {
    String baseUrl = 'https://coco.test',
  }) => MobileSyncController._(store, baseUrl);

  final MobileLocalStore store;
  String _baseUrl;
  String get baseUrl => _baseUrl;
  bool localOnly = false;
  bool pairing = false;
  MobileConnectionState connection = MobileConnectionState.starting;
  String? error;
  String syncPhase = '尚未检查';
  String? activeSyncItem;
  String? lastSyncAt;
  int pending = 0;
  MobileAgentProposal? incomingProposal;
  String? pendingPairingSecret;
  Timer? _timer;
  bool _busy = false;
  bool _syncAgain = false;
  Completer<void>? _syncCompleted;

  static Future<MobileSyncController> create() async {
    final store = await MobileLocalStore.open();
    const configured = String.fromEnvironment('COCO_SERVER_URL');
    final base = kIsWeb
        ? (configured.isNotEmpty ? configured : mobileBrowserUri.origin)
        : await store.serverOrigin ?? '';
    final controller = MobileSyncController._(store, base);
    if (!kIsWeb) {
      await controller._ai.restore();
      await controller.cloud.restore();
    }
    await controller.initialize();
    return controller;
  }

  Future<void> initialize() async {
    final token = await store.token;
    pending = await store.pendingCount();
    lastSyncAt = await store.lastSyncAt;
    final browserUri = kIsWeb ? mobileBrowserUri : Uri();
    final fragment = browserUri.fragment;
    final pairingSecret =
        mobileStoredPairingSecret ??
        (fragment.startsWith('pair=') ? fragment.substring(5) : null);
    pendingPairingSecret = pairingSecret;
    final proposalId =
        browserUri.queryParameters['proposal'] ??
        (fragment.startsWith('proposal=')
            ? fragment.substring('proposal='.length)
            : null);
    if (cloud.enabled) {
      localOnly = token == null;
      connection = MobileConnectionState.pairedOffline;
      unawaited(cloud.sync());
    } else if (token == null &&
        pairingSecret != null &&
        pairingSecret.isNotEmpty) {
      await pair(pairingSecret);
    } else if (token == null && !kIsWeb) {
      await useLocalMode();
    } else if (token == null || (!kIsWeb && baseUrl.isEmpty)) {
      connection = MobileConnectionState.unpaired;
      notifyListeners();
    } else {
      connection = MobileConnectionState.pairedOffline;
      if (kIsWeb) {
        await sync();
      } else {
        unawaited(sync());
      }
      if (proposalId != null) {
        await loadProposal(proposalId);
      }
    }
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!cloud.enabled) unawaited(sync());
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _client.close();
    cloud.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> useLocalMode() async {
    if (kIsWeb || pairing || await store.token != null) return;
    await store.setLocalOnly(true);
    localOnly = true;
    connection = MobileConnectionState.pairedOffline;
    syncPhase = '仅保存在此设备';
    error = null;
    notifyListeners();
  }

  Future<void> pair(String secret, {String? origin}) async {
    if (pairing ||
        localOnly ||
        _busy ||
        connection != MobileConnectionState.unpaired &&
            connection != MobileConnectionState.starting) {
      return;
    }
    final target = kIsWeb ? baseUrl : MobilePairing.originOf(origin ?? baseUrl);
    pairing = true;
    pendingPairingSecret = secret;
    connection = MobileConnectionState.unpaired;
    syncPhase = '正在连接电脑';
    activeSyncItem = null;
    error = null;
    notifyListeners();
    try {
      if (!kIsWeb && await store.token != null) {
        throw StateError('请先解除当前配对');
      }
      final response = await http
          .post(
            Uri.parse('$target/api/v1/pair/complete'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'secret': secret, 'deviceName': '我的 iPhone'}),
          )
          .timeout(const Duration(seconds: 15));
      final body = _decode(response);
      final token = body['token'];
      final deviceId = body['deviceId'];
      if (token is! String ||
          deviceId is! String ||
          token.isEmpty ||
          deviceId.isEmpty) {
        throw StateError('电脑返回了无效的配对信息');
      }
      await store.savePairing(
        serverOrigin: kIsWeb ? null : target,
        token: token,
        deviceId: deviceId,
        // A newly paired phone must pull the full server history.  The server
        // revision in the pairing response is informational, not a cursor.
        revision: 0,
      );
      _baseUrl = target;
      clearMobileStoredPairingSecret();
      pendingPairingSecret = null;
      connection = MobileConnectionState.pairedOffline;
      await sync();
    } catch (e) {
      connection = MobileConnectionState.unpaired;
      error = _message(e);
    } finally {
      pairing = false;
      notifyListeners();
    }
  }

  Future<void> sync() async {
    if (cloud.enabled) return cloud.sync();
    if (cloud.busy) return;
    if (_busy) {
      _syncAgain = true;
      // Callers opening a history view must not read the cache before the
      // in-flight pull has finished.
      await _syncCompleted?.future;
      return;
    }
    if (localOnly ||
        baseUrl.isEmpty ||
        connection == MobileConnectionState.unpaired) {
      return;
    }
    _busy = true;
    _syncCompleted = Completer<void>();
    connection = MobileConnectionState.syncing;
    syncPhase = '正在连接电脑';
    activeSyncItem = null;
    error = null;
    notifyListeners();
    try {
      if (await store.token == null) {
        connection = MobileConnectionState.pairedOffline;
        return;
      }
      final health = await _get('/api/v1/health');
      if (((health['version'] as num?)?.toInt() ?? 0) < 2) {
        throw StateError('电脑端 Coco 需要从托盘彻底退出并重启；手机手账修改已保留，重启后再同步');
      }
      syncPhase = '正在上传照片';
      notifyListeners();
      await _uploadAssets();
      final mutations = await store.pendingMutations();
      syncPhase = '正在上传记录';
      notifyListeners();
      for (var offset = 0; offset < mutations.length; offset += 100) {
        final end = (offset + 100).clamp(0, mutations.length);
        activeSyncItem = '第 ${offset + 1}–$end 项修改';
        final response = await _pushMutations(mutations.sublist(offset, end));
        final accepted = (response['accepted'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => item['mutationId']?.toString())
            .whereType<String>();
        await store.removeAccepted(accepted);
      }
      var after = await store.revision;
      var more = true;
      activeSyncItem = null;
      syncPhase = '正在获取电脑更新';
      notifyListeners();
      while (more) {
        final response = await _get('/api/v1/sync/pull?after=$after&limit=500');
        await store.applyPull(response);
        after = (response['cursor'] as num?)?.toInt() ?? after;
        more = response['hasMore'] == true;
      }
      pending = await store.pendingCount();
      lastSyncAt = await store.lastSyncAt;
      connection = MobileConnectionState.online;
      syncPhase = '同步完成';
      activeSyncItem = null;
    } catch (e) {
      pending = await store.pendingCount();
      connection = MobileConnectionState.pairedOffline;
      error = _message(e);
      syncPhase = '同步中断';
    } finally {
      _busy = false;
      notifyListeners();
      _syncCompleted?.complete();
      _syncCompleted = null;
      if (_syncAgain) {
        _syncAgain = false;
        unawaited(sync());
      }
    }
  }

  Future<List<Map<String, dynamic>>> records(String entity) =>
      store.records(entity);

  Future<List<MobilePendingItem>> pendingDiagnostics() =>
      store.pendingDiagnostics();

  Future<String> get themeModeName => store.themeModeName;

  Future<void> setThemeModeName(String value) => store.setThemeModeName(value);

  Future<Map<String, dynamic>?> journalDraft(String key) =>
      store.journalDraft(key);

  Future<void> saveJournalDraft(String key, Map<String, dynamic> draft) =>
      store.saveJournalDraft(key, draft);

  Future<void> removeJournalDraft(String key) => store.removeJournalDraft(key);

  Future<List<Map<String, dynamic>>> journalVersions(String key) =>
      store.journalVersions(key);

  Future<void> addJournalVersion(String key, Map<String, dynamic> version) =>
      store.addJournalVersion(key, version);

  Future<void> upsert(
    String entity,
    Map<String, dynamic> payload, {
    String? syncId,
  }) async {
    await store.upsert(entity, payload, syncId: syncId);
    final imageHashes = <String>[
      if ((entity == 'diet' || entity == 'inbox') &&
          payload['imageAsset'] is String)
        payload['imageAsset'] as String,
      if (entity == 'journal' && payload['imageAssets'] is List)
        for (final value in payload['imageAssets'] as List) value.toString(),
    ];
    for (final hash in imageHashes) {
      await store.markAssetPending(hash);
    }
    pending = await store.pendingCount();
    notifyListeners();
    _afterEdit();
  }

  Future<void> delete(String entity, String syncId) async {
    await store.delete(entity, syncId);
    pending = await store.pendingCount();
    notifyListeners();
    _afterEdit();
  }

  Future<String> saveAsset(Uint8List bytes) async {
    if (bytes.length > 15 * 1024 * 1024) throw StateError('图片超过 15 MB');
    final hash = await store.saveAsset(bytes);
    notifyListeners();
    return hash;
  }

  String assetUrl(String hash) => '$baseUrl/api/v1/assets/$hash';

  Future<Uint8List?> localAsset(String hash) => store.assetBytes(hash);

  Future<List<String>> cachedAssetHashes() => store.cachedAssetHashes();

  Future<Uint8List?> asset(String hash) async {
    final cached = await store.assetBytes(hash);
    if (cached != null) return cached;
    if (cloud.enabled ||
        !hasDesktop ||
        connection != MobileConnectionState.online) {
      return null;
    }
    try {
      final response = await http
          .get(
            Uri.parse('$baseUrl/api/v1/assets/$hash'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 ||
          response.bodyBytes.length > 15 * 1024 * 1024) {
        return null;
      }
      return await store.cacheRemoteAsset(hash, response.bodyBytes)
          ? response.bodyBytes
          : null;
    } catch (_) {
      return null;
    }
  }

  String perspective = '今日';
  DateTime viewedDate = DateTime.now();
  String? undoId;
  Future<String?> suggestion() async {
    final now = DateTime.now(), records = await store.records('schedule');
    final written = (await store.records('journal')).any((r) {
      final d = DateTime.tryParse('${r["payload"]["date"]}')?.toLocal();
      return d != null && sameDay(now, d);
    });
    return ContextAssembler.suggestion(
      [
        for (var i = 0; i < 3; i++)
          for (final v in occurrencesForDay(
            records,
            now.add(Duration(days: i)),
          ))
            {
              'start': v.start.toIso8601String(),
              'end': v.end.toIso8601String(),
              'title': v.payload['title'],
              'done': v.isDone,
              'locked': v.isRecurring || v.payload['isLocked'] == true,
              'deadline': v.payload['isDeadline'] == true,
            },
      ],
      written,
      now,
    );
  }

  void Function(String)? ignite;
  void Function(int)? navigate;
  PendingChat? pendingChat;
  PendingChat startChat(String text, String session, {String? view}) {
    final request = PendingChat(text, session);
    pendingChat = request;
    request.result = _completeChat(request, view);
    return request;
  }

  Future<MobileAgentProposal?> _completeChat(
    PendingChat request,
    String? view,
  ) async {
    try {
      final value = await askCoco(
        request.text,
        sessionId: request.session,
        trace: request.trace,
        view: view,
      );
      if (value.reply.trim().isEmpty && value.actions.isEmpty) {
        throw const FormatException('没有收到有效回复');
      }
      incomingProposal = value.actions.isEmpty && value.extra['tool'] == null
          ? null
          : value;
      request.completed = true;
      request.reply = value.reply;
      return value;
    } catch (e) {
      request.error = e is FormatException ? e.message : e.toString();
      request.completed = true;
      return null;
    }
  }

  Future<MobileAgentProposal> askCoco(
    String message, {
    required String sessionId,
    bool writing = false,
    AgentTrace? trace,
    String? view,
  }) async {
    final progress = trace ?? AgentTrace();
    try {
      if (kIsWeb && !canUseAI) throw StateError(aiHint);
      final result = await _ai.ask(
        message,
        sessionId,
        writing: writing,
        trace: progress,
        perspective: view ?? perspective,
        relay: !kIsWeb
            ? null
            : (instruction, history) async {
                final data = await _post('/api/v1/assistant/propose', {
                  'workflow': true,
                  'message': message,
                  'instruction': instruction,
                  'history': history,
                });
                return AgentOrchestrator.decode(data['answer'] as String);
              },
      );
      if (!writing) await _changed();
      return result;
    } finally {
      progress.finish();
    }
  }

  void editTime(String id, int index, DateTime start, int minutes) =>
      _ai.editTime(id, index, start, minutes);
  Future<void> undoAI(String id) async {
    await _ai.undo(id);
    undoId = null;
    await _changed();
  }

  Future<void> _changed() async {
    pending = await store.pendingCount();
    if (!_disposed) {
      notifyListeners();
      _afterEdit();
    }
  }

  Future<void> confirmProposal(String proposalId, Iterable<int> indexes) async {
    if (proposalId.startsWith('phone-')) {
      await _ai.confirm(proposalId, indexes);
      undoId = proposalId;
      await _changed();
      return;
    }
    await _post('/api/v1/assistant/proposals/$proposalId/confirm', {
      'actionIndexes': indexes.toList(),
    });
    await sync();
  }

  Future<Map<String, dynamic>> notificationStatus() =>
      _get('/api/v1/notifications/status');

  Future<void> registerNotification({
    required String endpoint,
    required String p256dh,
    required String auth,
  }) async {
    await _post('/api/v1/notifications/subscribe', {
      'endpoint': endpoint,
      'p256dh': p256dh,
      'auth': auth,
    });
  }

  Future<void> setNotificationDisplayMode(String mode) async {
    await _post('/api/v1/notifications/preferences', {'displayMode': mode});
  }

  Future<void> setNotificationQuietHours(String? start, String? end) async {
    await _post('/api/v1/notifications/quiet-hours', {
      'start': start,
      'end': end,
    });
  }

  Future<void> removeNotification() async {
    await _post('/api/v1/notifications/unsubscribe', {});
  }

  Future<String> sendTestNotification() async {
    final result = await _post('/api/v1/notifications/test', {});
    return result['message']?.toString() ?? '测试提醒已发送';
  }

  Future<void> snoozeNotification({
    required String entity,
    required String syncId,
    required DateTime at,
    int minutes = 10,
  }) async {
    await _post('/api/v1/notifications/snooze', {
      'entity': entity,
      'syncId': syncId,
      'at': at.toUtc().toIso8601String(),
      'minutes': minutes,
    });
  }

  Future<void> loadProposal(String proposalId) async {
    if (proposalId.isEmpty || connection != MobileConnectionState.online) {
      return;
    }
    try {
      final response = await _get('/api/v1/assistant/proposals/$proposalId');
      incomingProposal = MobileAgentProposal(
        id: response['proposalId']?.toString() ?? proposalId,
        reply: response['reply']?.toString() ?? '',
        sessionId: response['sessionId']?.toString() ?? '',
        actions: (response['actions'] as List? ?? const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList(),
      );
      notifyListeners();
    } catch (e) {
      error = _message(e);
      notifyListeners();
    }
  }

  Future<String?> get shortcutToken => store.token;

  Future<Map<String, dynamic>> analyzeFood(Uint8List bytes) async {
    if (!kIsWeb) return _ai.image(bytes, timetable: false);
    if (!hasDesktop || connection != MobileConnectionState.online) {
      throw StateError('网页版需要连接电脑');
    }
    final response = await http
        .post(
          Uri.parse('$baseUrl/api/v1/vision/analyze'),
          headers: {
            ...await _headers(),
            'content-type': 'application/octet-stream',
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 100));
    return _decode(response);
  }

  Future<Map<String, dynamic>> analyzeTimetable(
    Uint8List bytes,
    String mime,
  ) async {
    if (!kIsWeb) return _ai.image(bytes, timetable: true);
    if (!hasDesktop || connection != MobileConnectionState.online) {
      throw StateError('网页版需要连接电脑');
    }
    final response = await http
        .post(
          Uri.parse('$baseUrl/api/v1/vision/timetable'),
          headers: {...await _headers(), 'content-type': mime},
          body: bytes,
        )
        .timeout(const Duration(seconds: 100));
    return _decode(response);
  }

  Future<void> importSchedules(List<Map<String, dynamic>> payloads) async {
    await store.upsertManySchedules(payloads);
    pending = await store.pendingCount();
    notifyListeners();
    _afterEdit();
  }

  Future<void> forgetDevice() async {
    if (_busy || pairing) return;
    await store.clearPairing();
    await store.setLocalOnly(false);
    localOnly = false;
    error = null;
    connection = MobileConnectionState.unpaired;
    notifyListeners();
  }

  /// Revoke on the host first so sync, AI and push access stop immediately.
  Future<void> revokeThisDevice() async {
    if (connection != MobileConnectionState.online) {
      throw StateError('请先连接电脑，再解除配对');
    }
    final id = await store.deviceId;
    if (id == null || id.isEmpty) throw StateError('找不到这台手机的配对信息');
    await _post('/api/v1/devices/$id/revoke', {});
    await store.clearPairing();
    connection = MobileConnectionState.unpaired;
    notifyListeners();
  }

  Future<void> _uploadAssets() async {
    for (final asset in await store.pendingAssets()) {
      final hash = asset['hash']?.toString() ?? '';
      final bytes = asset['bytes'];
      activeSyncItem = '照片 ${hash.length >= 8 ? hash.substring(0, 8) : hash}';
      notifyListeners();
      if (hash.isEmpty || bytes is! Uint8List) {
        throw StateError('手机缓存中的照片无法读取，请重新选择照片');
      }
      try {
        final exists = await http
            .head(
              Uri.parse('$baseUrl/api/v1/assets/$hash'),
              headers: await _headers(),
            )
            .timeout(const Duration(seconds: 10));
        if (exists.statusCode != 200) {
          final response = await http
              .put(
                Uri.parse('$baseUrl/api/v1/assets/$hash'),
                headers: {
                  ...await _headers(),
                  'content-type': 'application/octet-stream',
                },
                body: bytes,
              )
              .timeout(const Duration(seconds: 60));
          _decode(response);
        }
        await store.markAssetUploaded(hash);
      } catch (error) {
        throw StateError('照片 ${hash.substring(0, 8)} 上传失败：${_message(error)}');
      }
    }
  }

  Future<Map<String, dynamic>> _pushMutations(
    List<Map<String, dynamic>> batch,
  ) async {
    Future<Map<String, dynamic>> post(List<Map<String, dynamic>> items) =>
        _post('/api/v1/sync/push', {'mutations': items});
    try {
      return await post(batch);
    } on MobileApiException catch (error) {
      if (error.code != 'asset_missing') rethrow;
      final hashes = <String>{};
      for (final mutation in batch) {
        final payload = mutation['payload'];
        if (payload is! Map) continue;
        if (payload['imageAsset'] is String) {
          hashes.add(payload['imageAsset'] as String);
        }
        if (payload['imageAssets'] is List) {
          hashes.addAll(
            (payload['imageAssets'] as List).map((item) => '$item'),
          );
        }
      }
      var recovered = false;
      for (final hash in hashes) {
        if (await store.assetBytes(hash) == null) continue;
        await store.markAssetPending(hash);
        recovered = true;
      }
      if (recovered) {
        syncPhase = '正在补传缺失照片';
        notifyListeners();
        await _uploadAssets();
        try {
          return await post(batch);
        } on MobileApiException catch (retryError) {
          if (retryError.code != 'asset_missing') rethrow;
        }
      }
      // Only on a content error: isolate the bad record without repeatedly
      // retrying a connection failure. Successful items keep their receipts.
      for (final mutation in batch) {
        try {
          final response = await post([mutation]);
          final accepted = (response['accepted'] as List? ?? const [])
              .whereType<Map>()
              .map((item) => item['mutationId']?.toString())
              .whereType<String>();
          await store.removeAccepted(accepted);
        } on MobileApiException catch (itemError) {
          if (itemError.code != 'asset_missing') rethrow;
          final payload = mutation['payload'];
          final title = payload is Map
              ? payload['title']?.toString().trim() ?? ''
              : '';
          final label = title.isEmpty ? '一条记录' : '「$title」';
          throw StateError('$label 的照片在手机缓存或电脑端缺失，请打开这条记录重新选择照片');
        }
      }
      return {'accepted': <dynamic>[]};
    }
  }

  Future<Map<String, String>> _headers() async {
    final token = await store.token;
    if (token == null) throw StateError('设备尚未配对');
    return {'authorization': 'Bearer $token'};
  }

  Future<Map<String, dynamic>> _get(String path) async {
    final response = await http
        .get(Uri.parse('$baseUrl$path'), headers: await _headers())
        .timeout(const Duration(seconds: 30));
    return _decode(response);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl$path'),
          headers: {...await _headers(), 'content-type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 90));
    return _decode(response);
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> body = {};
    try {
      body = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
    } catch (_) {
      if (response.statusCode >= 200 && response.statusCode < 300) return body;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final rawError = body['error'];
      final message = rawError is Map ? rawError['message']?.toString() : null;
      throw MobileApiException(
        response.statusCode,
        rawError is Map
            ? rawError['code']?.toString() ?? 'request_failed'
            : 'request_failed',
        message ?? '请求失败（${response.statusCode}）',
      );
    }
    return body;
  }

  String _message(Object error) {
    final text = error.toString().replaceFirst('Bad state: ', '');
    if (text.contains('TimeoutException')) {
      return '连接电脑超时，请检查 Coco 和 Tailscale 是否在线';
    }
    if (text.contains('XMLHttpRequest') || text.contains('ClientException')) {
      return '无法连接电脑，离线修改会在恢复连接后同步';
    }
    return text;
  }
}
