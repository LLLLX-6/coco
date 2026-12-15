import 'mobile_notifications_stub.dart'
    if (dart.library.html) 'mobile_notifications_web.dart'
    as platform;
import 'mobile_push_subscription.dart';

bool get mobilePushSupported => platform.mobilePushSupported;
bool get mobilePushInstalled => platform.mobilePushInstalled;
String get mobilePushPermission => platform.mobilePushPermission;
Future<String?> mobilePushEndpoint() => platform.mobilePushEndpoint();
Future<MobilePushSubscription> subscribeMobilePush(String publicKey) =>
    platform.subscribeMobilePush(publicKey);
Future<void> unsubscribeMobilePush() => platform.unsubscribeMobilePush();
