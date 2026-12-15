import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'coco_mascot.dart';

/// Shared day cover. The figure stays anchored to the lower edge as text grows.
class DayCover extends StatelessWidget {
  const DayCover({
    super.key,
    required this.date,
    required this.greeting,
    required this.mood,
    required this.done,
    required this.total,
    required this.onTap,
  });
  final String date, greeting;
  final MascotMood mood;
  final int done, total;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xffedf6ff) : const Color(0xff123557);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 600;
        final gap = wide ? 32.0 : 18.0;
        final figure = wide
            ? 254.0
            : box.maxWidth.clamp(170.0, 222.0).toDouble();
        final inset = wide ? box.maxWidth * .10 : 0.0;
        final space = wide ? inset + figure * .75 : figure * .51;
        return Material(
          color: dark ? const Color(0xff1a354f) : const Color(0xffe2f1fb),
          borderRadius: BorderRadius.circular(wide ? 26 : 22),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _CoastPainter(dark: dark, wide: wide),
                  ),
                ),
              ),
              Positioned(
                bottom: -figure * .29,
                right: inset - figure * .25,
                child: CocoMascot(size: figure, mood: mood, float: false),
              ),
              Container(
                alignment: Alignment.centerLeft,
                constraints: BoxConstraints(minHeight: wide ? 190 : 164),
                padding: EdgeInsets.fromLTRB(gap, 20, space, 26),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      date,
                      style: TextStyle(
                        color: ink.withValues(alpha: .8),
                        fontSize: wide ? 14 : 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      greeting,
                      style: TextStyle(
                        fontSize: wide ? 38 : 29,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.7,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Material(
                      color: dark
                          ? const Color(0xff172e46)
                          : const Color(0xedffffff),
                      borderRadius: BorderRadius.circular(22),
                      child: InkWell(
                        onTap: onTap,
                        borderRadius: BorderRadius.circular(22),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox.square(
                                dimension: 16,
                                child: total == 0
                                    ? Icon(
                                        Icons.add_rounded,
                                        size: 16,
                                        color: ink,
                                      )
                                    : CircularProgressIndicator(
                                        strokeWidth: 3,
                                        strokeCap: StrokeCap.round,
                                        value: done / total,
                                        backgroundColor: ink.withValues(
                                          alpha: .15,
                                        ),
                                        color: ink,
                                      ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  total == 0
                                      ? '安排今天'
                                      : done == total
                                      ? '今日已完成'
                                      : '已完成 $done / $total',
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: ink,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CoastPainter extends CustomPainter {
  const _CoastPainter({required this.dark, required this.wide});
  final bool dark, wide;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final p = Paint();
    final sun = Offset(w * (.57), h * .48);
    final radius = math.min(h * .25, w * .11);
    p.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? const [Color(0xff142c4a), Color(0xff385d83), Color(0xffbf9f94)]
          : const [Color(0xffcce6fb), Color(0xffe5f3fc), Color(0xffffefd4)],
      stops: const [0, .44, .76],
    ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, p);
    p.shader = null;
    canvas.drawCircle(
      sun,
      radius,
      p..color = dark ? const Color(0xffffedc3) : const Color(0xffffdf92),
    );
    if (dark) {
      canvas.drawCircle(
        sun.translate(-radius * .35, -radius * .31),
        radius * .91,
        p..color = const Color(0xff385777),
      );
    }
    final bay = Path()
      ..moveTo(w * .32, h * .71)
      ..quadraticBezierTo(w * .54, h * .68, w * .64, h * .57)
      ..quadraticBezierTo(w * .71, h * .48, w * .82, h * .54)
      ..lineTo(w, h * .35)
      ..lineTo(w, h * .75)
      ..lineTo(w * .32, h * .75)
      ..close();
    canvas.drawPath(
      bay,
      p..color = dark ? const Color(0xff375575) : const Color(0xffbad6e6),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * .7, w, h * .3),
      p..color = dark ? const Color(0xff204767) : const Color(0xff98cde4),
    );
    final shore = Path()
      ..moveTo(0, h * .8)
      ..cubicTo(w * .26, h * .75, w * .49, h * 1.01, w, h * .80)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      shore,
      p..color = dark ? const Color(0xff153a5a) : const Color(0xff77b5d4),
    );
    p
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xbffff8d8);
    for (var i = 0; i < 7; i++) {
      final x = sun.dx + math.sin(i * 4) * radius * .39;
      final y = h * .722 + i * 4.4;
      final d = radius * (.64 - .07 * i);
      canvas.drawLine(Offset(x - d, y), Offset(x + d, y), p);
    }
    p
      ..style = PaintingStyle.stroke
      ..color = dark ? const Color(0xffbcd3ec) : const Color(0xff56809e);
    for (final bird in [
      (0.47, 0.21, 7.0),
      (0.52, 0.15, 4.5),
      (0.64, 0.24, 5.0),
    ]) {
      final x = bird.$1 * w + (w < 325 ? 26 : 0), y = bird.$2 * h, r = bird.$3;
      canvas.drawPath(
        Path()
          ..moveTo(x - r, y - 2)
          ..quadraticBezierTo(x - r * .4, y - 3, x, y + 1)
          ..quadraticBezierTo(x + r * .4, y - 4, x + r, y - 4),
        p,
      );
    }
    final veil = dark ? const Color(0xff18304c) : const Color(0xffecf6ff);
    p
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        colors: [veil, veil.withValues(alpha: .91), veil.withValues(alpha: 0)],
        stops: [0, wide ? .24 : .34, wide ? .52 : .68],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, p);
  }

  @override
  bool shouldRepaint(_CoastPainter old) => old.dark != dark || old.wide != wide;
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.detail, this.action});
  final String title;
  final String? detail;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 27,
                  height: 1.2,
                ),
              ),
              if (detail != null) ...[
                const SizedBox(height: 5),
                Text(
                  detail!,
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
        ...[action].whereType<Widget>(),
      ],
    );
  }
}
