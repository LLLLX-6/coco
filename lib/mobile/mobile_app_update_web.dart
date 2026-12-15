// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:html' as html;

/// The web shell keeps this flag until the waiting worker takes control, so an
/// update found before Flutter starts is still visible in the app.
bool get mobileAppUpdateAvailable =>
    html.window.sessionStorage['coco_update_available'] == '1';

final Stream<void> mobileAppUpdateEvents = html.window.onMessage
    .where(
      (event) =>
          event.source == html.window && event.data == 'COCO_UPDATE_AVAILABLE',
    )
    .map((_) {});

void applyMobileAppUpdate() {
  html.window.postMessage('COCO_APPLY_UPDATE', html.window.location.origin);
}

void setMobileChrome(String mode) {
  html.document.documentElement?.setAttribute('data-coco-theme', mode);
}
