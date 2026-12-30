import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/platform/platform_utils.dart';
import '../../core/theme/songnest_theme.dart';

/// Cartoon-style squash-and-stretch interactive button/card wrapper.
/// Squishes gently on press down (`scaleX: 1.05, scaleY: 0.91`) and springs
/// back with a crisp elastic overshoot. Respects system Reduce Motion.
class BouncyTap extends StatefulWidget {
  const BouncyTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.haptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool haptic;

  @override
  State<BouncyTap> createState() => _BouncyTapState();
}

class _BouncyTapState extends State<BouncyTap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
      value: 1.0,
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onDown(TapDownDetails _) {
    if (!widget.enabled || widget.onTap == null) return;
    if (context.reduceMotion) return;
    setState(() => _pressed = true);
    _ctrl.animateTo(
      0.0,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOutCubic,
    );
  }

  void _release() {
    if (!_pressed) return;
    setState(() => _pressed = false);
    if (context.reduceMotion) {
      _ctrl.value = 1.0;
      return;
    }
    _ctrl.animateTo(
      1.0,
      duration: const Duration(milliseconds: 420),
      curve: Curves.elasticOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final playful = context.playfulMotion && !context.reduceMotion;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: playful ? _onDown : null,
      onTapUp: playful ? (_) => _release() : null,
      onTapCancel: playful ? _release : null,
      onLongPress: widget.enabled ? widget.onLongPress : null,
      onTap: widget.enabled && widget.onTap != null
          ? () {
              if (widget.haptic) Haptics.selectionClick();
              widget.onTap!();
            }
          : null,
      child: playful
          ? AnimatedBuilder(
              animation: _ctrl,
              builder: (context, child) {
                final t = _ctrl.value;
                // t=0 -> squished (wider, shorter); t=1 -> normal; elastic overshoot >1 pops taller!
                final sx = 1.0 + (1.0 - t) * 0.055;
                final sy = 1.0 - (1.0 - t) * 0.095;
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                  child: child,
                );
              },
              child: widget.child,
            )
          : widget.child,
    );
  }
}

/// Staggered spring pop-in entrance animation for cards and shelves.
class StaggeredPopIn extends StatefulWidget {
  const StaggeredPopIn({
    super.key,
    required this.child,
    this.index = 0,
    this.delayStep = const Duration(milliseconds: 35),
  });

  final Widget child;
  final int index;
  final Duration delayStep;

  @override
  State<StaggeredPopIn> createState() => _StaggeredPopInState();
}

class _StaggeredPopInState extends State<StaggeredPopIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _scale = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack),
    );
    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: const Interval(0.0, 0.65)),
    );

    final delayMs = (widget.index.clamp(0, 8) * widget.delayStep.inMilliseconds);
    if (delayMs == 0) {
      _ctrl.forward();
    } else {
      Future<void>.delayed(Duration(milliseconds: delayMs), () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!context.playfulMotion || context.reduceMotion) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fade,
      child: ScaleTransition(
        scale: _scale,
        child: widget.child,
      ),
    );
  }
}

enum VinylBuddyMood { happy, sleepy, searching, offline }

/// Cute cartoon vinyl-disc character with headphones, blinking expressive eyes,
/// gentle float bob, and orbiting musical notes tinted by the active theme.
class VinylBuddy extends StatefulWidget {
  const VinylBuddy({
    super.key,
    this.mood = VinylBuddyMood.happy,
    this.size = 86,
  });

  final VinylBuddyMood mood;
  final double size;

  @override
  State<VinylBuddy> createState() => _VinylBuddyState();
}

class _VinylBuddyState extends State<VinylBuddy>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final staticMode = context.reduceMotion || !context.playfulMotion;

    return SizedBox(
      width: widget.size * 1.25,
      height: widget.size * 1.15,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _VinylBuddyPainter(
              t: staticMode ? 0.15 : _ctrl.value,
              mood: widget.mood,
              primary: c.primary,
              accent: c.accent,
              surface: c.card,
              outline: c.foreground,
            ),
          );
        },
      ),
    );
  }
}

class _VinylBuddyPainter extends CustomPainter {
  _VinylBuddyPainter({
    required this.t,
    required this.mood,
    required this.primary,
    required this.accent,
    required this.surface,
    required this.outline,
  });

  final double t;
  final VinylBuddyMood mood;
  final Color primary;
  final Color accent;
  final Color surface;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final bob = math.sin(t * 2 * math.pi) * 3.8;
    final tilt = math.sin(t * 2 * math.pi) * 0.045;
    final cx = size.width / 2;
    final cy = size.height * 0.54 + bob;
    final r = math.min(size.width, size.height) * 0.34;

    // Soft ground shadow shrinking as buddy floats up
    final shadowScale = 1.0 - (bob / 24.0);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, size.height * 0.94),
        width: r * 1.45 * shadowScale,
        height: r * 0.22 * shadowScale,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.16),
    );

    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(tilt);

    // Headphones headband arc
    final bandPaint = Paint()
      ..color = primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.18
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(0, -r * 0.04), radius: r * 1.08),
      math.pi * 1.08,
      math.pi * 0.84,
      false,
      bandPaint,
    );

    // Vinyl disc body
    final discPaint = Paint()..color = const Color(0xFF191822);
    canvas.drawCircle(Offset.zero, r, discPaint);

    // Subtle vinyl grooves
    final groovePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(Offset.zero, r * 0.82, groovePaint);
    canvas.drawCircle(Offset.zero, r * 0.68, groovePaint);

    // Cute center colored label face
    final labelPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [primary, accent],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 0.54));
    canvas.drawCircle(Offset.zero, r * 0.54, labelPaint);

    // Headphone earcups on left and right
    final cupPaint = Paint()..color = accent;
    final cupStroke = Paint()
      ..color = const Color(0xFF191822)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final dir in [-1.0, 1.0]) {
      final cupRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(dir * r * 1.02, -r * 0.02),
          width: r * 0.30,
          height: r * 0.54,
        ),
        Radius.circular(r * 0.14),
      );
      canvas.drawRRect(cupRect, cupPaint);
      canvas.drawRRect(cupRect, cupStroke);
    }

    // Blinking cartoon eyes
    final isBlinking = t > 0.84 && t < 0.90;
    final eyePaint = Paint()
      ..color = const Color(0xFF16151E)
      ..style = PaintingStyle.fill;
    final eyeStroke = Paint()
      ..color = const Color(0xFF16151E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    final eyeY = -r * 0.08;
    final eyeOffsetX = r * 0.20;
    for (final dir in [-1.0, 1.0]) {
      final ex = dir * eyeOffsetX;
      if (isBlinking || mood == VinylBuddyMood.sleepy) {
        canvas.drawLine(
          Offset(ex - r * 0.08, eyeY),
          Offset(ex + r * 0.08, eyeY),
          eyeStroke,
        );
      } else if (mood == VinylBuddyMood.offline) {
        // Cute dizzy X eyes
        final d = r * 0.065;
        canvas.drawLine(Offset(ex - d, eyeY - d), Offset(ex + d, eyeY + d), eyeStroke);
        canvas.drawLine(Offset(ex + d, eyeY - d), Offset(ex - d, eyeY + d), eyeStroke);
      } else {
        canvas.drawCircle(Offset(ex, eyeY), r * 0.085, eyePaint);
        // Tiny cartoon eye shine dot
        canvas.drawCircle(
          Offset(ex - r * 0.025, eyeY - r * 0.028),
          r * 0.03,
          Paint()..color = Colors.white,
        );
      }
    }

    // Rosy cartoon cheeks
    final cheekPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..style = PaintingStyle.fill;
    canvas.drawOval(
      Rect.fromCenter(center: Offset(-r * 0.30, r * 0.08), width: r * 0.14, height: r * 0.08),
      cheekPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(r * 0.30, r * 0.08), width: r * 0.14, height: r * 0.08),
      cheekPaint,
    );

    // Mouth expression
    final mouthPaint = Paint()
      ..color = const Color(0xFF16151E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    if (mood == VinylBuddyMood.offline) {
      // Wobbly frown
      final p = Path()
        ..moveTo(-r * 0.14, r * 0.22)
        ..quadraticBezierTo(0, r * 0.10, r * 0.14, r * 0.22);
      canvas.drawPath(p, mouthPaint);
    } else if (mood == VinylBuddyMood.searching) {
      // Curious 'o' mouth
      canvas.drawCircle(Offset(0, r * 0.18), r * 0.065, mouthPaint);
    } else {
      // Happy cartoon smile
      final p = Path()
        ..moveTo(-r * 0.15, r * 0.13)
        ..quadraticBezierTo(0, r * 0.27, r * 0.15, r * 0.13);
      canvas.drawPath(p, mouthPaint);
    }

    canvas.restore();

    // Floating musical notes around the headphones
    if (mood != VinylBuddyMood.offline) {
      _drawNote(
        canvas,
        Offset(cx + r * 1.15, cy - r * 0.72 + math.sin((t + 0.2) * 2 * math.pi) * 5),
        r * 0.22,
        primary,
        (0.55 + 0.45 * math.sin(t * 2 * math.pi)).clamp(0.25, 1.0),
      );
      _drawNote(
        canvas,
        Offset(cx - r * 1.18, cy - r * 0.58 + math.cos((t + 0.4) * 2 * math.pi) * 5),
        r * 0.18,
        accent,
        (0.55 + 0.45 * math.cos(t * 2 * math.pi)).clamp(0.25, 1.0),
      );
    }
  }

  void _drawNote(
    Canvas canvas,
    Offset pos,
    double sz,
    Color color,
    double alpha,
  ) {
    final p = Paint()
      ..color = color.withValues(alpha: alpha)
      ..style = PaintingStyle.fill;
    final stem = Paint()
      ..color = color.withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(
      Rect.fromCenter(center: pos, width: sz * 0.85, height: sz * 0.62),
      p,
    );
    final top = Offset(pos.dx + sz * 0.34, pos.dy - sz * 1.25);
    canvas.drawLine(Offset(pos.dx + sz * 0.34, pos.dy), top, stem);
    canvas.drawLine(top, Offset(top.dx + sz * 0.45, top.dy + sz * 0.25), stem);
  }

  @override
  bool shouldRepaint(covariant _VinylBuddyPainter old) =>
      old.t != t ||
      old.mood != mood ||
      old.primary != primary ||
      old.accent != accent;
}
