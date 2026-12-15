/// Only accept Coco HTTPS origins or the exact fragment format from SyncState.
/// The secret never becomes part of the origin used for subsequent requests.
class MobilePairing {
  const MobilePairing(this.origin, this.secret);

  final String origin;
  final String secret;

  static String originOf(String input) {
    final raw = input.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        RegExp(r'[\s\\@%]').hasMatch(raw) ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const FormatException('请输入电脑端显示的 HTTPS 地址');
    }
    return uri.origin;
  }

  factory MobilePairing.parse(String input, String code) {
    final parts = input.trim().split('#');
    final origin = originOf(parts.first);
    if (parts.length > 1) {
      final match = RegExp(r'^pair=([A-Za-z0-9_-]{43})$')
          .firstMatch(parts.last);
      if (parts.length != 2 || match == null) {
        throw const FormatException('配对链接不完整，请重新复制');
      }
      return MobilePairing(origin, match[1]!);
    }
    final secret = code.trim().toUpperCase();
    if (!RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(secret)) {
      throw const FormatException('请输入电脑显示的 8 位配对码');
    }
    return MobilePairing(origin, secret);
  }
}
