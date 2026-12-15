const Stream<void> mobileOnlineEvents = Stream<void>.empty();
const Stream<Uri> mobileNotificationOpenEvents = Stream<Uri>.empty();

Uri get mobileBrowserUri => Uri.base;

String? get mobileStoredPairingSecret => null;

void clearMobileStoredPairingSecret() {}
