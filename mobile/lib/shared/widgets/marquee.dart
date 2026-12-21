import 'package:flutter/material.dart';

import '../../core/theme/songnest_theme.dart';

/// Spotify-style marquee matching `web/src/components/marquee.tsx`:
/// stays ellipsized when overflow <= 24px or under reduced motion; otherwise
/// scrolls at ~45px/s with a 15% rest at each end.
class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.text,
    required this.style,
    this.textAlign = TextAlign.left,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  double _overflow = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _ctrl.reset();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _syncAnimation(double overflow, bool reduceMotion) {
    if (reduceMotion || overflow <= 24) {
      if (_ctrl.isAnimating) _ctrl.stop();
      _overflow = 0;
      return;
    }
    if ((overflow - _overflow).abs() > 1 || !_ctrl.isAnimating) {
      _overflow = overflow;
      final secs = (2.8 + overflow / 45.0).clamp(3.0, 24.0);
      _ctrl.duration = Duration(milliseconds: (secs * 1000).round());
      _ctrl.repeat();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = context.reduceMotion;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tp = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout();

        final overflow = (tp.width - constraints.maxWidth).clamp(0.0, 4000.0);
        if (reduceMotion || overflow <= 24) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _syncAnimation(0, reduceMotion);
          });
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: widget.textAlign,
            style: widget.style,
          );
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncAnimation(overflow + 12, reduceMotion);
        });

        return ClipRect(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, child) {
              // 0..0.15 rest at start, 0.15..0.85 scroll, 0.85..1.0 rest at end
              final t = _ctrl.value;
              final double frac;
              if (t <= 0.15) {
                frac = 0;
              } else if (t >= 0.85) {
                frac = 1;
              } else {
                frac = (t - 0.15) / 0.70;
              }
              return Transform.translate(
                offset: Offset(-frac * (overflow + 12), 0),
                child: child,
              );
            },
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Text(widget.text, maxLines: 1, style: widget.style),
            ),
          ),
        );
      },
    );
  }
}
