import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/songnest_theme.dart';
import 'liquid_glass.dart';

/// Translucent surface that renders Apple Liquid Glass when Liquid Glass mode
/// is active, and preserves the original frosted `.glass-bar` in Classic mode.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.sigma = 20,
    this.opacity = 0.72,
    this.border,
    this.padding,
    this.useBackdropShader = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double sigma;
  final double opacity;
  final BoxBorder? border;
  final EdgeInsetsGeometry? padding;
  final bool useBackdropShader;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (context.isLiquidGlass) {
      return LiquidGlassSurface(
        borderRadius: borderRadius,
        tintColor: c.background,
        tintOpacity: (opacity * 0.45).clamp(0.18, 0.62),
        useBackdropShader: useBackdropShader,
        padding: padding,
        child: child,
      );
    }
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
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget img = Image.asset(
      'assets/images/songnest_logo.png',
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Container(
        width: size,
        height: size,
        color: c.primary,
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          size: size * 0.55,
          color: c.primaryForeground,
        ),
      ),
    );
    if (!isDark) {
      img = ColorFiltered(colorFilter: _invertFilter, child: img);
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: c.foreground.withValues(alpha: isDark ? 0.22 : 0.16),
          width: 1.0,
        ),
      ),
      child: ClipOval(child: img),
    );
  }
}
