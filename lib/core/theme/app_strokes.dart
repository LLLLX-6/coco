import 'package:flutter/material.dart';

extension AppStrokes on ColorScheme {
  bool get isNight => brightness == Brightness.dark;
  Color get structure =>
      isNight ? const Color(0x14ffffff) : const Color(0x0f000000);
  Color get frame =>
      isNight ? const Color(0x1affffff) : const Color(0x12000000);
  Color get hairline =>
      isNight ? const Color(0x0affffff) : const Color(0x0a000000);
  Color get guide =>
      isNight ? const Color(0x1fffffff) : const Color(0x1a000000);
  List<BoxShadow> get ambient => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isNight ? .18 : .055),
      blurRadius: 24,
      offset: const Offset(0, 6),
    ),
  ];
}

BorderRadius insideRadius(double outer, double inset) =>
    BorderRadius.circular((outer - inset).clamp(4.0, outer));

class FocusOutline extends OutlineInputBorder {
  FocusOutline(Color accent)
    : super(
        borderSide: BorderSide(color: accent),
        borderRadius: BorderRadius.circular(8),
      );

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) {
    final shape = borderRadius.toRRect(rect);
    canvas.drawDRRect(
      shape.inflate(3),
      shape,
      Paint()..color = borderSide.color.withValues(alpha: .18),
    );
    super.paint(
      canvas,
      rect,
      gapStart: gapStart,
      gapExtent: gapExtent,
      gapPercentage: gapPercentage,
      textDirection: textDirection,
    );
  }
}
