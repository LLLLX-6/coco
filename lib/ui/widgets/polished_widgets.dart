import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/theme/app_strokes.dart';

class DashedBorderBox extends StatefulWidget {
  const DashedBorderBox({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  State<DashedBorderBox> createState() => _DashedState();
}

class _DashedState extends State<DashedBorderBox> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return InkWell(
      onTap: widget.onTap,
      onHover: widget.onTap == null ? null : (v) => setState(() => hover = v),
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: hover ? c.primary.withValues(alpha: .045) : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: CustomPaint(
          foregroundPainter: GuidePainter(
            hover ? c.primary.withValues(alpha: .45) : c.guide,
            solid: hover,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class GuidePainter extends CustomPainter {
  const GuidePainter(this.color, {this.solid = false, this.line = false});
  final Color color;
  final bool solid, line;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    if (line) {
      path.lineTo(size.width, 0);
    } else {
      path.addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.5),
          const Radius.circular(8),
        ),
      );
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (solid) {
      canvas.drawPath(path, paint);
      return;
    }
    for (final metric in path.computeMetrics()) {
      for (double i = 0; i < metric.length; i += 8) {
        canvas.drawPath(metric.extractPath(i, i + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(GuidePainter old) =>
      old.color != color || old.solid != solid || old.line != line;
}

class ThingsCheckbox extends StatefulWidget {
  const ThingsCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;
  @override
  State<ThingsCheckbox> createState() => _ThingsState();
}

class _ThingsState extends State<ThingsCheckbox> {
  bool hover = false, focus = false;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final hot = hover || focus;
    final accent = c.isNight ? const Color(0xff3876b4) : c.primary;
    return Semantics(
      checked: widget.value,
      label: widget.semanticLabel,
      enabled: widget.onChanged != null,
      child: InkWell(
        onTap: widget.onChanged == null
            ? null
            : () => widget.onChanged!(!widget.value),
        onHover: (v) => setState(() => hover = v),
        onFocusChange: (v) => setState(() => focus = v),
        borderRadius: BorderRadius.circular(8),
        hoverColor: Colors.transparent,
        child: SizedBox.square(
          dimension: Theme.of(context).visualDensity == VisualDensity.compact
              ? 32
              : 40,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                color: widget.value
                    ? accent
                    : hot
                    ? c.primary.withValues(alpha: .06)
                    : Colors.transparent,
                border: Border.all(
                  width: 1.5,
                  color: widget.value
                      ? accent
                      : hot
                      ? c.primary
                      : c.isNight
                      ? const Color(0xff4b5563)
                      : const Color(0xffcbd5e1),
                ),
              ),
              child: AnimatedOpacity(
                opacity: widget.value ? 1 : 0,
                duration: const Duration(milliseconds: 120),
                child: const CustomPaint(painter: _Tick()),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tick extends CustomPainter {
  const _Tick();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(2.5, 7)
        ..lineTo(5.7, 10)
        ..lineTo(11.5, 4),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.75
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Tick old) => false;
}

class ThingsTile extends StatelessWidget {
  const ThingsTile({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    this.subtitle,
    this.dense,
    this.visualDensity,
    this.contentPadding,
    this.controlAffinity = ListTileControlAffinity.trailing,
  });
  final bool value;
  final ValueChanged<bool?>? onChanged;
  final Widget title;
  final Widget? subtitle;
  final bool? dense;
  final VisualDensity? visualDensity;
  final EdgeInsetsGeometry? contentPadding;
  final ListTileControlAffinity controlAffinity;
  @override
  Widget build(BuildContext context) {
    final box = ThingsCheckbox(value: value, onChanged: onChanged);
    final leading = controlAffinity == ListTileControlAffinity.leading;
    return ListTile(
      title: title,
      subtitle: subtitle,
      dense: dense,
      visualDensity: visualDensity,
      contentPadding: contentPadding,
      leading: leading ? box : null,
      trailing: leading ? null : box,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => onChanged!(!value),
    );
  }
}

class KeycapBadge extends StatelessWidget {
  const KeycapBadge(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final side = BorderSide(color: c.frame);
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: c.isNight ? const Color(0xff23252e) : Colors.white,
        borderRadius: BorderRadius.circular(5),
        border: Border.fromBorderSide(side),
        boxShadow: [
          BoxShadow(
            color: c.isNight
                ? const Color(0xff0b0c0e)
                : const Color(0xffd1d5db),
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'Consolas',
            fontSize: 11,
            color: c.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class CalendarEventBlock extends StatelessWidget {
  const CalendarEventBlock({
    super.key,
    required this.color,
    required this.child,
    this.muted = false,
  });
  final Color color;
  final Widget child;
  final bool muted;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          color.withValues(
            alpha: muted
                ? .08
                : c.isNight
                ? .22
                : .12,
          ),
          c.surface,
        ),
        border: Border.all(color: color.withValues(alpha: .15), width: .75),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Stack(
        children: [
          Positioned(
            left: decorationInset,
            top: 4,
            bottom: 4,
            width: 3,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ],
      ),
    );
  }

  static const decorationInset = 3.0;
}

class StatusTag extends StatelessWidget {
  const StatusTag(this.label, this.color, {super.key, this.dot = true});
  final String label;
  final Color color;
  final bool dot;
  @override
  Widget build(BuildContext context) => Container(
    height: 22,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      border: Border.all(color: color.withValues(alpha: .22)),
      borderRadius: BorderRadius.circular(dot ? 999 : 5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot) ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );
}

class FrostedDock extends StatelessWidget {
  const FrostedDock(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(14);
    return DecoratedBox(
      decoration: BoxDecoration(boxShadow: c.ambient, borderRadius: radius),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            height: 44,
            padding: const EdgeInsets.all(5),
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: c.frame),
            ),
            color: c.isNight
                ? const Color(0xeb1e2028)
                : const Color(0xebffffff),
            child: Material(
              type: MaterialType.transparency,
              child: IconButtonTheme(
                data: IconButtonThemeData(
                  style: IconButton.styleFrom(
                    iconSize: 15,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(34, 34),
                    fixedSize: const Size(34, 34),
                    shape: RoundedRectangleBorder(
                      borderRadius: insideRadius(14, 5),
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, button) in children.indexed) ...[
                      if (i != 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Container(
                            width: 1,
                            height: 16,
                            color: c.structure,
                          ),
                        ),
                      button,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CocoPortrait extends StatelessWidget {
  const CocoPortrait({super.key, this.size = 32});
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.surface,
                border: Border.all(width: .5, color: c.guide),
              ),
              child: ClipOval(
                child: ColoredBox(
                  color: c.primaryContainer,
                  child: Transform.scale(
                    scale: 3.4,
                    alignment: const Alignment(0, -.9),
                    child: Image.asset(
                      'assets/mascot/idle.png',
                      fit: BoxFit.contain,
                      alignment: Alignment.topCenter,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              height: 11,
              width: 11,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xff32b47b),
                border: Border.all(color: c.surface, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class FocusRingPainter extends CustomPainter {
  const FocusRingPainter(this.progress, this.color, this.track);
  final double progress;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size size) {
    final arc = (Offset.zero & size).deflate(4);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = track
      ..strokeWidth = 5;
    canvas.drawOval(arc, p);
    if (progress > 0) {
      canvas.drawArc(
        arc,
        -math.pi / 2,
        2 * math.pi * progress.clamp(0, 1),
        false,
        p
          ..color = color
          ..strokeWidth = 6,
      );
    }
  }

  @override
  bool shouldRepaint(FocusRingPainter old) =>
      progress != old.progress || color != old.color || track != old.track;
}
