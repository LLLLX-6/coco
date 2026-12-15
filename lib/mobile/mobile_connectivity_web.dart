// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:html' as html;

final Stream<void> mobileOnlineEvents = html.window.onOnline.map((_) {});
final Stream<Uri> mobileNotificationOpenEvents =
    html.window.navigator.serviceWorker?.onMessage
        .where(
          (event) =>
              event.data is String &&
              (event.data as String).startsWith('COCO_OPEN_REMINDER'),
        )
        .map((event) {
          final value = event.data as String;
          if (value == 'COCO_OPEN_REMINDERS') return Uri();
          return Uri.tryParse(value.replaceFirst('COCO_OPEN_REMINDER', '')) ??
              Uri();
        }) ??
    const Stream<Uri>.empty();

/// `Uri.base` follows the document's `<base>` element and therefore drops the
/// pairing fragment. Read the actual browser location for QR-code entry URLs.
Uri get mobileBrowserUri => Uri.parse(html.window.location.href);

String? get mobileStoredPairingSecret =>
    html.window.sessionStorage['coco_pair_secret'];

void clearMobileStoredPairingSecret() {
  html.window.sessionStorage.remove('coco_pair_secret');
}
