import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/platform/platform_utils.dart';
import '../../core/theme/songnest_theme.dart';

/// Tactile burst button with expanding ring + 12 radial particles mirroring
/// `web/src/components/burst-button.tsx`.
class BurstButton extends StatefulWidget {
  const BurstButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onAction,
    this.pressed = false,
    this.burstOnActivateOnly = false,
    this.busy = false,
    this.disabled = false,
    this.particleColor,
    this.size = 44,
  });

  final Widget icon;
  final String label;
  final VoidCallback onAction;
  final bool pressed;
  final bool burstOnActivateOnly;
  final bool busy;
  final bool disabled;
  final Color? particleColor;
  final double size;

  @override
  State<BurstButton> createState() => _BurstButtonState();
}

class _BurstButtonState extends State<BurstButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _burstCtrl;

  @override
  void initState() {
    super.initState();
    _burstCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  @override
  void dispose() {
    _burstCtrl.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (widget.disabled || widget.busy) return;
    Haptics.lightImpact();
    final shouldBurst = !widget.burstOnActivateOnly || !widget.pressed;
    if (shouldBurst && !context.reduceMotion) {
      _burstCtrl.forward(from: 0);
    }
    widget.onAction();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final burstColor = widget.particleColor ?? c.primary;

    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTap: _handleTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: _burstCtrl,
                builder: (context, _) {
                  if (_burstCtrl.value == 0 || _burstCtrl.value == 1) {
                    return const SizedBox.shrink();
                  }
                  return CustomPaint(
                    size: Size(widget.size * 1.8, widget.size * 1.8),
                    painter: _BurstPainter(
                      t: _burstCtrl.value,
                      color: burstColor,
                    ),
                  );
                },
              ),
              AnimatedBuilder(
                animation: _burstCtrl,
                builder: (context, child) {
                  final scale = _burstCtrl.value > 0 && _burstCtrl.value < 0.4
                      ? 1.0 + 0.22 * math.sin((_burstCtrl.value / 0.4) * math.pi)
                      : 1.0;
                  return Transform.scale(scale: scale, child: child);
                },
                child: Opacity(
                  opacity: widget.disabled ? 0.5 : 1.0,
                  child: widget.busy
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.foreground,
                          ),
                        )
                      : widget.icon,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter({required this.t, required this.color});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width * 0.46;

    // Expanding ring
    final ringAlpha = (1.0 - t).clamp(0.0, 1.0);
    final ringPaint = Paint()
      ..color = color.withValues(alpha: ringAlpha * 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * (1 - t * 0.5);
    canvas.drawCircle(center, maxR * 0.35 + maxR * 0.45 * Curves.easeOut.transform(t), ringPaint);

    // 12 radial cartoon particles: alternating dots, 4-point stars, and musical notes
    final pPaint = Paint()
      ..color = color.withValues(alpha: (1.0 - t).clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;
    final stemPaint = Paint()
      ..color = color.withValues(alpha: (1.0 - t).clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final dist = maxR * Curves.easeOutBack.transform(t.clamp(0.0, 1.0));
    final radius = 2.8 * (1.0 - t * 0.65);
    for (var i = 0; i < 12; i++) {
      final angle = (i / 12) * 2 * math.pi;
      final jitter = i.isEven ? 1.0 : 0.78;
      final pt = Offset(
        center.dx + math.cos(angle) * dist * jitter,
        center.dy + math.sin(angle) * dist * jitter,
      );
      if (i % 4 == 0) {
        // Tiny bouncing musical note
        canvas.drawOval(
          Rect.fromCenter(center: pt, width: radius * 2.1, height: radius * 1.5),
          pPaint,
        );
        final top = Offset(pt.dx + radius * 0.85, pt.dy - radius * 2.8);
        canvas.drawLine(Offset(pt.dx + radius * 0.85, pt.dy), top, stemPaint);
        canvas.drawLine(
          top,
          Offset(top.dx + radius * 1.1, top.dy + radius * 0.6),
          stemPaint,
        );
      } else if (i % 4 == 2) {
        // 4-point cartoon sparkle star
        final s = radius * 1.65;
        final star = Path()
          ..moveTo(pt.dx, pt.dy - s)
          ..quadraticBezierTo(pt.dx, pt.dy, pt.dx + s, pt.dy)
          ..quadraticBezierTo(pt.dx, pt.dy, pt.dx, pt.dy + s)
          ..quadraticBezierTo(pt.dx, pt.dy, pt.dx - s, pt.dy)
          ..quadraticBezierTo(pt.dx, pt.dy, pt.dx, pt.dy - s)
          ..close();
        canvas.drawPath(star, pPaint);
      } else {
        canvas.drawCircle(pt, radius, pPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) =>
      old.t != t || old.color != color;
}
