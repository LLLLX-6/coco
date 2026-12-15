import 'mobile_push_subscription.dart';

bool get mobilePushSupported => false;
bool get mobilePushInstalled => false;
String get mobilePushPermission => 'unsupported';
Future<String?> mobilePushEndpoint() async => null;
Future<MobilePushSubscription> subscribeMobilePush(String publicKey) async =>
    throw UnsupportedError('此设备暂不支持主屏幕网页通知');
Future<void> unsubscribeMobilePush() async {}
