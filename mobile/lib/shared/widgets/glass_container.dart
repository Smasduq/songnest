import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/songnest_theme.dart';

/// Frosted translucent surface mirroring `.glass-bar` in `web/src/index.css`.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.sigma = 20,
    this.opacity = 0.72,
    this.border,
    this.padding,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double sigma;
  final double opacity;
  final BoxBorder? border;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: c.background.withValues(alpha: opacity),
            borderRadius: borderRadius,
            border: border,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Theme-adaptive Songnest brand mark (white-on-black inverted in light mode).
class SongnestLogoMark extends StatelessWidget {
  const SongnestLogoMark({super.key, this.size = 32});

  final double size;

  static const ColorFilter _invertFilter = ColorFilter.matrix(<double>[
    -1, 0, 0, 0, 255,
    0, -1, 0, 0, 255,
    0, 0, -1, 0, 255,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget img = ClipOval(
      child: Image.asset(
        'assets/images/songnest_logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: size,
          height: size,
          color: context.colors.primary,
          alignment: Alignment.center,
          child: Icon(
            Icons.music_note_rounded,
            size: size * 0.55,
            color: context.colors.primaryForeground,
          ),
        ),
      ),
    );
    if (!isDark) {
      img = ColorFiltered(colorFilter: _invertFilter, child: img);
    }
    return img;
  }
}
