import 'package:flutter/material.dart';

import 'app_strokes.dart';

extension AppTokens on ColorScheme {
  Color get paperCanvas =>
      isNight ? const Color(0xff111216) : const Color(0xfff4f5f7);
  Color get plainCanvas => isNight ? const Color(0xff141519) : Colors.white;
  Color get glass =>
      isNight ? const Color(0xeb1c1d24) : const Color(0xebffffff);
  Color get todayTint =>
      isNight ? const Color(0xff5e6ad2) : const Color(0xffef4444);
  List<BoxShadow> get paperShadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isNight ? .19 : .045),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
    BoxShadow(color: hairline, blurRadius: 3, offset: const Offset(0, 1)),
  ];
}
