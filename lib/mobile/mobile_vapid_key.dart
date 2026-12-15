import 'dart:convert';

/// The Push API accepts an unpadded base64url-encoded P-256 public key as a
/// string. Keep it a string across the Dart-to-JavaScript boundary: converting
/// a Dart Uint8List inside the legacy dart:html options map can be interpreted
/// as a DOMString by WebKit instead of a JavaScript BufferSource.
String validateMobileVapidPublicKey(String key) {
  final value = key.trim();
  if (!RegExp(r'^[A-Za-z0-9_-]{87}$').hasMatch(value)) {
    throw const FormatException('电脑返回的通知公钥格式无效，请重启 Windows Coco 后重试');
  }
  final bytes = base64Url.decode(base64Url.normalize(value));
  if (bytes.length != 65 || bytes.first != 4) {
    throw const FormatException('电脑返回的通知公钥不是有效的 P-256 格式');
  }
  return value;
}
