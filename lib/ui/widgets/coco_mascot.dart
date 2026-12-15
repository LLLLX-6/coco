import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Coco 的状态会切换对应的高清姿态，并驱动克制、平滑的动作。
enum MascotMood {
  idle,
  thinking,
  alert,
  focusing,
  celebrating,
  sleeping,
  greeting,
  planning,
  encouraging,
}

/// 原创长金发高清插画助手。
///
/// 使用高分辨率透明素材，在主界面和悬浮人物放大时保持清晰。
class CocoMascot extends StatefulWidget {
  const CocoMascot({
    super.key,
    this.mood = MascotMood.idle,
    this.size = 64,
    this.float = true,
  });

  final MascotMood mood;
  final double size;
  final bool float;

  @override
  State<CocoMascot> createState() => _CocoMascotState();
}

class _CocoMascotState extends State<CocoMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _duration(widget.mood),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  void _syncAnimation() {
    final active =
        widget.float &&
        !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    if (active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void didUpdateWidget(covariant CocoMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood) {
      _controller.stop();
      _controller.duration = _duration(widget.mood);
    }
    _syncAnimation();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Duration _duration(MascotMood mood) => switch (mood) {
    MascotMood.alert => const Duration(milliseconds: 680),
    MascotMood.celebrating => const Duration(milliseconds: 920),
    MascotMood.thinking => const Duration(milliseconds: 2400),
    MascotMood.focusing => const Duration(milliseconds: 2800),
    MascotMood.sleeping => const Duration(milliseconds: 3400),
    MascotMood.greeting => const Duration(milliseconds: 1800),
    MascotMood.planning => const Duration(milliseconds: 2600),
    MascotMood.encouraging => const Duration(milliseconds: 1350),
    MascotMood.idle => const Duration(milliseconds: 3000),
  };

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Semantics(
      image: true,
      label: 'Coco ${_moodLabel(widget.mood)}',
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final phase = reduceMotion ? 0.0 : _controller.value;
            final pose = _pose(phase);
            return Transform.translate(
              offset: pose.offset,
              child: Transform.rotate(angle: pose.rotation, child: child),
            );
          },
          child: SizedBox.square(
            dimension: widget.size,
            child: Image.asset(
              'assets/mascot/${widget.mood.name}.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
              isAntiAlias: true,
            ),
          ),
        ),
      ),
    );
  }

  ({Offset offset, double rotation}) _pose(double phase) {
    if (!widget.float) return (offset: Offset.zero, rotation: 0.0);
    final wave = math.sin(phase * math.pi * 2);
    return switch (widget.mood) {
      MascotMood.idle => (
        offset: Offset(0, wave * widget.size * .018),
        rotation: wave * .008,
      ),
      MascotMood.thinking => (
        offset: Offset(0, wave * widget.size * .01),
        rotation: -.018 + wave * .005,
      ),
      MascotMood.alert => (
        offset: Offset(wave * widget.size * .018, -wave.abs() * 1.2),
        rotation: wave * .016,
      ),
      MascotMood.focusing => (offset: Offset(0, wave * .8), rotation: 0),
      MascotMood.celebrating => (
        offset: Offset(0, -wave.abs() * widget.size * .045),
        rotation: wave * .012,
      ),
      MascotMood.sleeping => (offset: Offset(0, wave * .7), rotation: .008),
      MascotMood.greeting => (
        offset: Offset(0, wave * widget.size * .012),
        rotation: wave * .007,
      ),
      MascotMood.planning => (
        offset: Offset(0, wave * widget.size * .008),
        rotation: wave * .003,
      ),
      MascotMood.encouraging => (
        offset: Offset(0, -wave.abs() * widget.size * .022),
        rotation: wave * .008,
      ),
    };
  }

  String _moodLabel(MascotMood mood) => switch (mood) {
    MascotMood.idle => '正在陪伴你',
    MascotMood.thinking => '正在思考',
    MascotMood.alert => '正在提醒你',
    MascotMood.focusing => '正在专注',
    MascotMood.celebrating => '正在为你庆祝',
    MascotMood.sleeping => '正在休息',
    MascotMood.greeting => '正在向你问好',
    MascotMood.planning => '正在陪你规划',
    MascotMood.encouraging => '正在给你加油',
  };
}
