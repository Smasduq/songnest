import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/artwork/artwork_color_extractor.dart';
import '../../core/theme/songnest_theme.dart';

/// Animated 4-point star sparkles overlaid on text, mirroring
/// `web/src/components/ui/sparkles-text.tsx`. Disabled under reduced motion.
class SparklesText extends StatefulWidget {
  const SparklesText({
    super.key,
    required this.text,
    required this.style,
    this.colors = ArtworkPalette.fallback,
    this.sparklesCount = 8,
    this.textAlign = TextAlign.left,
  });

  final String text;
  final TextStyle style;
  final ArtworkPalette colors;
  final int sparklesCount;
  final TextAlign textAlign;

  @override
  State<SparklesText> createState() => _SparklesTextState();
}

class _SparklesTextState extends State<SparklesText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final List<_StarSeed> _seeds;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
    final rng = math.Random(widget.text.hashCode ^ 0x5A17);
    _seeds = List.generate(
      widget.sparklesCount,
      (i) => _StarSeed(
        xFrac: 0.04 + rng.nextDouble() * 0.92,
        yFrac: 0.05 + rng.nextDouble() * 0.90,
        phase: rng.nextDouble(),
        scale: 0.65 + rng.nextDouble() * 0.65,
        useFirst: i.isEven,
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textWidget = Text(
      widget.text,
      textAlign: widget.textAlign,
      style: widget.style,
    );
    if (context.reduceMotion || widget.sparklesCount <= 0) {
      return textWidget;
    }

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        return CustomPaint(
          foregroundPainter: _SparklesPainter(
            progress: _ctrl.value,
            seeds: _seeds,
            first: widget.colors.first,
            second: widget.colors.second,
          ),
          child: child,
        );
      },
      child: textWidget,
    );
  }
}

class _StarSeed {
  const _StarSeed({
    required this.xFrac,
    required this.yFrac,
    required this.phase,
    required this.scale,
    required this.useFirst,
  });

  final double xFrac;
  final double yFrac;
  final double phase;
  final double scale;
  final bool useFirst;
}

class _SparklesPainter extends CustomPainter {
  _SparklesPainter({
    required this.progress,
    required this.seeds,
    required this.first,
    required this.second,
  });

  final double progress;
  final List<_StarSeed> seeds;
  final Color first;
  final Color second;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    for (final s in seeds) {
      final cycle = (progress + s.phase) % 1.0;
      final pulse = math.sin(cycle * math.pi);
      if (pulse <= 0.05) continue;

      final cx = size.width * s.xFrac;
      final cy = size.height * s.yFrac;
      final r = 7.5 * s.scale * pulse;
      final rot = cycle * math.pi * 0.75;

      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(rot);

      final path = Path()
        ..moveTo(0, -r)
        ..quadraticBezierTo(0, 0, r, 0)
        ..quadraticBezierTo(0, 0, 0, r)
        ..quadraticBezierTo(0, 0, -r, 0)
        ..quadraticBezierTo(0, 0, 0, -r)
        ..close();

      final color = (s.useFirst ? first : second)
          .withValues(alpha: (pulse * 0.92).clamp(0.0, 1.0));
      canvas.drawPath(path, Paint()..color = color);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SparklesPainter old) =>
      old.progress != progress || old.first != first || old.second != second;
}
