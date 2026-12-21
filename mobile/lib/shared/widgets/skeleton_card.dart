import 'package:flutter/material.dart';

import '../../core/theme/songnest_theme.dart';

/// Soft pulsing skeleton row used during initial loads & searches.
class SkeletonCard extends StatefulWidget {
  const SkeletonCard({super.key, this.height = 68});

  final double height;

  @override
  State<SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<SkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (context.reduceMotion) {
      return Container(
        height: widget.height,
        decoration: BoxDecoration(
          color: c.muted,
          borderRadius: BorderRadius.circular(16),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final alpha = 0.45 + 0.45 * _controller.value;
        return Container(
          height: widget.height,
          decoration: BoxDecoration(
            color: c.muted.withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(16),
          ),
        );
      },
    );
  }
}
