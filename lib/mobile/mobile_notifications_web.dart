// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:html' as html;
import 'dart:convert';
import 'dart:typed_data';

import 'mobile_push_subscription.dart';
import 'mobile_vapid_key.dart';

bool get mobilePushSupported =>
    html.window.navigator.serviceWorker != null &&
    html.Notification.permission != null;

bool get mobilePushInstalled =>
    html.window.matchMedia('(display-mode: standalone)').matches;

String get mobilePushPermission =>
    html.Notification.permission ?? 'unsupported';

Future<html.PushManager> _manager() async {
  final container = html.window.navigator.serviceWorker;
  if (container == null) throw StateError('浏览器不支持网页通知');
  final registration = await container.ready.timeout(
    const Duration(seconds: 10),
  );
  final manager = registration.pushManager;
  if (manager == null) throw StateError('请从 iPhone 主屏幕打开 Coco');
  return manager;
}

Future<String?> mobilePushEndpoint() async {
  if (!mobilePushSupported) return null;
  try {
    final dynamic subscription = await (await _manager()).getSubscription();
    return subscription is html.PushSubscription ? subscription.endpoint : null;
  } catch (_) {
    return null;
  }
}

MobilePushSubscription _details(html.PushSubscription subscription) {
  final endpoint = subscription.endpoint;
  final key = subscription.getKey('p256dh');
  final auth = subscription.getKey('auth');
  if (endpoint == null || endpoint.isEmpty || key == null || auth == null) {
    throw StateError('手机没有返回完整的通知加密信息，请关闭并重新开启通知');
  }
  String encode(ByteBuffer bytes) =>
      base64UrlEncode(Uint8List.view(bytes)).replaceAll('=', '');
  return MobilePushSubscription(
    endpoint: endpoint,
    p256dh: encode(key),
    auth: encode(auth),
  );
}

Future<MobilePushSubscription> subscribeMobilePush(String publicKey) async {
  if (!mobilePushInstalled) throw StateError('请先把 Coco 添加到主屏幕，再从图标打开');
  if (!mobilePushSupported) throw StateError('当前 iOS 或浏览器不支持网页通知');
  final applicationServerKey = validateMobileVapidPublicKey(publicKey);
  // Requesting permission must begin in the direct button-tap call stack.
  final permission = await html.Notification.requestPermission();
  if (permission != 'granted') {
    throw StateError('通知权限未开启，请在 iPhone 设置中允许 Coco 通知');
  }
  final manager = await _manager();
  final dynamic existing = await manager.getSubscription();
  if (existing is html.PushSubscription && existing.endpoint != null) {
    return _details(existing);
  }
  final subscription = await manager.subscribe({
    'userVisibleOnly': true,
    'applicationServerKey': applicationServerKey,
  });
  return _details(subscription);
}

Future<void> unsubscribeMobilePush() async {
  if (!mobilePushSupported) return;
  final dynamic subscription = await (await _manager()).getSubscription();
  if (subscription is html.PushSubscription) await subscription.unsubscribe();
}
