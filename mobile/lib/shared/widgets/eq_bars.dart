import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../core/theme/songnest_theme.dart';

/// 14-bar bouncing equalizer chip overlaid across the bottom of active track
/// artwork, mirroring `web/src/components/eq-bars.tsx`.
class EqChip extends StatefulWidget {
  const EqChip({
    super.key,
    required this.playing,
    this.barCount = 10,
  });

  final bool playing;
  final int barCount;

  @override
  State<EqChip> createState() => _EqChipState();
}

class _EqChipState extends State<EqChip> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant EqChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.playing && _controller.isAnimating) {
      _controller.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final reduceMotion = context.reduceMotion;
    final barColor = c.primary;
    final barAccent = c.accent;

    return Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 0.12),
              Colors.black.withValues(alpha: 0.62),
            ],
          ),
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(5, 0, 5, 5),
            child: SizedBox(
              height: 22,
              width: double.infinity,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _EqPainter(
                      progress: reduceMotion ? 0.5 : _controller.value,
                      barCount: widget.barCount,
                      color: barColor,
                      accentColor: barAccent,
                      staticFull: reduceMotion,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EqPainter extends CustomPainter {
  _EqPainter({
    required this.progress,
    required this.barCount,
    required this.color,
    required this.accentColor,
    required this.staticFull,
  });

  final double progress;
  final int barCount;
  final Color color;
  final Color accentColor;
  final bool staticFull;

  static const _speeds = [1.0, 1.5, 2.0, 1.25, 1.75, 1.1, 2.2, 1.4, 1.85, 1.3];
  static const _phases = [0.0, 1.1, 2.3, 0.6, 3.1, 1.8, 4.0, 2.7, 0.3, 3.6];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [color, accentColor],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.fill;
    const gap = 2.0;
    final totalGap = gap * (barCount - 1);
    final barW = ((size.width - totalGap) / barCount).clamp(1.5, 4.0);
    final startX = (size.width - (barW * barCount + totalGap)) / 2;

    for (var i = 0; i < barCount; i++) {
      final double scale;
      if (staticFull) {
        scale = 0.72;
      } else {
        final speed = _speeds[i % _speeds.length];
        final phase = _phases[i % _phases.length];
        final wave =
            0.5 + 0.5 * math.sin(progress * 2 * math.pi * speed + phase);
        scale = 0.25 + 0.75 * wave;
      }
      final h = size.height * scale;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          startX + i * (barW + gap),
          size.height - h,
          barW,
          h,
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _EqPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.accentColor != accentColor ||
      old.staticFull != staticFull;
}
