import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'cloud_storage.dart';
import 'cloud_sync.dart';
import 'cloud_vault.dart';

class CloudController extends ChangeNotifier {
  CloudController(this.replica);
  final CloudReplica replica;
  static const storage = CloudStorage();
  static const _name = 'coco.webdav.v1';
  CloudVault? _vault;
  bool get enabled => _vault != null;
  CloudAccount? get account => _vault?.account;
  bool busy = false;
  bool _closed = false;
  bool _retry = false;
  String? error;
  DateTime? lastSuccess;
  Timer? _timer;
  Timer? _debounce;

  Future<void> restore() async {
    try {
      final encoded = await storage.read(key: _name);
      if (encoded != null && !_closed) {
        _activate(CloudVault(CloudAccount.decode(encoded), http.Client()));
      }
    } catch (_) {
      error = '无法读取系统安全存储，请解锁设备后重试';
    }
  }

  void _activate(CloudVault vault) {
    _vault?.client.close();
    _vault = vault;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => sync());
  }

  void schedule() {
    if (!enabled || _closed) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 4), sync);
  }

  Future<void> connect(CloudAccount candidate, {required bool create}) async {
    if (busy) return;
    final trial = CloudVault(candidate, http.Client());
    await _work(() async {
      try {
        await CloudSync(replica, trial).run(create: create);
        await storage.write(key: _name, value: candidate.encode());
        if (await storage.read(key: _name) != candidate.encode()) {
          throw const CloudFailure('同步完成，但系统未能保存凭据，请检查钥匙串权限');
        }
        if (!_closed) _activate(trial);
      } finally {
        if (_vault != trial) trial.client.close();
      }
    });
  }

  Future<void> sync() async {
    final vault = _vault;
    if (_closed || vault == null) return;
    if (busy) {
      _retry = true;
      return;
    }
    _debounce?.cancel();
    await _work(() => CloudSync(replica, vault).run());
  }

  Future<void> _work(Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
      lastSuccess = DateTime.now();
    } on CloudFailure catch (e) {
      error = e.message;
    } on TimeoutException {
      error = '坚果云连接超时，稍后请重试';
    } on http.ClientException {
      error = '暂时无法连接坚果云，请检查网络';
    } catch (e) {
      error = '同步中断（${e.runtimeType}），本机记录已保留，请重试';
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
      if (_retry) {
        _retry = false;
        schedule();
      }
    }
  }

  Future<void> disconnect() async {
    if (busy) return;
    try {
      await storage.delete(key: _name);
      _timer?.cancel();
      _debounce?.cancel();
      _vault?.client.close();
      _vault = null;
      lastSuccess = null;
      error = null;
    } catch (_) {
      error = '无法移除本机云凭据，请重试';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _debounce?.cancel();
    _vault?.client.close();
    super.dispose();
  }
}
