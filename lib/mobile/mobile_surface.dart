import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_tokens.dart';
import '../core/theme/app_strokes.dart';
import '../ui/widgets/polished_widgets.dart';

class MobileScroll extends MaterialScrollBehavior {
  const MobileScroll();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

class Touch extends StatefulWidget {
  const Touch(
    this.child,
    this.tap, {
    super.key,
    this.hold,
    this.selection = false,
  });
  final Widget child;
  final VoidCallback tap;
  final VoidCallback? hold;
  final bool selection;
  @override
  State<Touch> createState() => _TouchState();
}

class _TouchState extends State<Touch> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => pressed = true),
      onTapCancel: () => setState(() => pressed = false),
      onTapUp: (_) => setState(() => pressed = false),
      onTap: () {
        if (widget.selection) {
          HapticFeedback.selectionClick();
        } else {
          HapticFeedback.lightImpact();
        }
        widget.tap();
      },
      onLongPress: widget.hold == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              widget.hold!();
            },
      child: AnimatedScale(
        scale: pressed ? .96 : 1,
        duration: const Duration(milliseconds: 80),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(widthFactor: 1, heightFactor: 1, child: widget.child),
        ),
      ),
    ),
  );
}

class MobileTitle extends StatelessWidget {
  const MobileTitle(
    this.label, {
    super.key,
    this.actions = const [],
    this.subtitle,
  });
  final String label;
  final String? subtitle;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return SliverAppBar(
      primary: false,
      automaticallyImplyLeading: false,
      pinned: true,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 48,
      expandedHeight: 76,
      flexibleSpace: LayoutBuilder(
        builder: (context, box) {
          final t = ((box.maxHeight - 48) / 28).clamp(0.0, 1.0);
          return ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: c.plainCanvas.withValues(alpha: (1 - t) * .87),
                  border: Border(
                    bottom: BorderSide(
                      color: Color.lerp(c.structure, Colors.transparent, t)!,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(
                            text: label,
                            style: TextStyle(
                              fontSize: 17 + 9 * t,
                              color: c.onSurface,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.6,
                            ),
                            children: [
                              if (subtitle != null)
                                TextSpan(
                                  text: '   $subtitle',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: c.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ...actions,
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class MobileDock extends StatelessWidget {
  const MobileDock(this.index, this.change, this.ask, this.quick, {super.key});
  final int index;
  final ValueChanged<int> change;
  final VoidCallback ask, quick;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    const tabs = [
      (0, '今日', Icons.wb_sunny_outlined, Color(0xffdc9126)),
      (1, '日历', Icons.calendar_today_outlined, Color(0xffec6167)),
      (5, '收集箱', Icons.inbox_outlined, Color(0xff4289df)),
      (4, '日记', Icons.menu_book_outlined, Color(0xff28a389)),
    ];
    final i = tabs.indexWhere((v) => v.$1 == index);
    final r = BorderRadius.circular(999);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: r, boxShadow: c.ambient),
              child: ClipRRect(
                borderRadius: r,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    height: 56,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(color: c.glass, borderRadius: r),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: r,
                      border: Border.all(
                        color: c.isNight
                            ? const Color(0x1effffff)
                            : const Color(0x14000000),
                      ),
                    ),
                    child: LayoutBuilder(
                      builder: (_, box) => Stack(
                        children: [
                          if (i >= 0)
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                              left: i * box.maxWidth / 4,
                              width: box.maxWidth / 4,
                              top: 0,
                              bottom: 0,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                decoration: BoxDecoration(
                                  color: tabs[i].$4.withValues(alpha: .14),
                                  borderRadius: r,
                                ),
                              ),
                            ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final tab in tabs)
                                Expanded(
                                  child: Semantics(
                                    selected: tab.$1 == index,
                                    label: tab.$2,
                                    child: Touch(
                                      Icon(
                                        tab.$3,
                                        size: 21,
                                        color: tab.$1 == index
                                            ? tab.$4
                                            : c.onSurfaceVariant,
                                      ),
                                      () => change(tab.$1),
                                      key: ValueKey('dock-${tab.$1}'),
                                      selection: true,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            label: '问 Coco，长按快速记录',
            child: Touch(
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: c.ambient,
                  border: Border.all(color: Colors.white24),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: c.isNight
                        ? const [Color(0xff7884ed), Color(0xff5e6ad2)]
                        : const [Color(0xff363a46), Color(0xff111216)],
                  ),
                ),
                child: const Center(child: CocoPortrait(size: 40)),
              ),
              ask,
              hold: quick,
              key: const ValueKey('coco-action'),
            ),
          ),
        ],
      ),
    );
  }
}
