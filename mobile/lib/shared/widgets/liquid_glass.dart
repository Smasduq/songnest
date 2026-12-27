import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme/songnest_theme.dart';
import 'playful_motion.dart';

/// Precompiled GPU fragment shader cache for Apple-style Liquid Glass optical
/// refraction on Flutter Impeller.
///
/// Automatically degrades to zero-shader Lite Optical Glass on Skia, older
/// Android devices without Vulkan/Impeller, headless widget tests, or whenever
/// the user disables GPU refraction in Settings.
class LiquidGlassShaderCache {
  LiquidGlassShaderCache._();

  static const String assetKey = 'shaders/liquid_glass.frag';

  static ui.FragmentProgram? _program;
  static Future<void>? _loading;

  /// Whether live GPU backdrop refraction is supported and loaded.
  static bool get isGpuRefractionAvailable =>
      ui.ImageFilter.isShaderFilterSupported && _program != null;

  /// Preloads the compiled `.frag` program once at app startup so the first
  /// glass surface renders with zero compilation jank.
  static Future<void> precache() {
    if (_program != null) return Future<void>.value();
    return _loading ??= _loadInternal();
  }

  static Future<void> _loadInternal() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    try {
      _program = await ui.FragmentProgram.fromAsset(assetKey);
    } catch (_) {
      // Safe fallback in test environments or unsupported renderers.
      _program = null;
    } finally {
      _loading = null;
    }
  }

  /// Creates a lightweight shader instance from the cached program.
  static ui.FragmentShader? createShader() => _program?.fragmentShader();
}

/// Apple iOS 26-inspired optical Liquid Glass surface.
///
/// Unlike frosted glass (`ImageFilter.blur`), Liquid Glass keeps the backdrop
/// crisp and clear while bending light around its beveled perimeter via a
/// single-pass GLSL fragment shader (on Impeller) paired with a two-light
/// opposing specular rim highlight.
///
/// Performance tiers:
/// - Floating chrome (`useBackdropShader: true`, default): uses live GPU
///   optical refraction when enabled and supported.
/// - Repeating list cards / buttons (`useBackdropShader: false`): uses
///   zero-shader Lite Optical Glass (specular rim + Fresnel sheen + crystal
///   tint) so scrolling stays locked at 60/120fps.
class LiquidGlassSurface extends StatefulWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.tintColor,
    this.tintOpacity,
    this.refraction,
    this.chromatic = 0.55,
    this.magnify = 0.0,
    this.specular = 1.0,
    this.useBackdropShader = true,
    this.showShadow = true,
    this.padding,
    this.width,
    this.height,
    this.globalRectOverride,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final Color? tintColor;
  final double? tintOpacity;

  /// Overrides `LiquidGlassConfig.refraction` when provided (`0.0..1.5`).
  final double? refraction;

  /// Subtle RGB chromatic dispersion along the curved bevel (`0.0..1.5`).
  final double chromatic;

  /// Convex lens magnification (`0.0..0.45`), boosted when dragging the nav lens.
  final double magnify;

  /// Specular rim highlight intensity (`0.0..1.8`).
  final double specular;

  /// When true, applies the live GPU backdrop refraction shader on floating
  /// chrome (if enabled in Settings and supported by Impeller). Set false for
  /// list items to avoid per-item backdrop passes.
  final bool useBackdropShader;

  final bool showShadow;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;

  /// Optional exact global screen rect in logical pixels for zero-frame-lag
  /// shader alignment on continuously animated lenses (e.g. sliding nav droplet).
  final Rect? globalRectOverride;

  @override
  State<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

class _LiquidGlassSurfaceState extends State<LiquidGlassSurface> {
  Rect? _globalRect;
  bool _measurementScheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.useBackdropShader) {
      LiquidGlassShaderCache.precache().then((_) {
        if (mounted && LiquidGlassShaderCache.isGpuRefractionAvailable) {
          setState(() {});
        }
      });
    }
  }

  void _scheduleMeasure() {
    if (_measurementScheduled || widget.globalRectOverride != null) return;
    _measurementScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementScheduled = false;
      if (!mounted) return;
      final ro = context.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize || !ro.attached) return;
      final origin = ro.localToGlobal(Offset.zero);
      final next = origin & ro.size;
      if (_globalRect == null ||
          (_globalRect!.left - next.left).abs() > 0.5 ||
          (_globalRect!.top - next.top).abs() > 0.5 ||
          (_globalRect!.width - next.width).abs() > 0.5 ||
          (_globalRect!.height - next.height).abs() > 0.5) {
        setState(() => _globalRect = next);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = context.liquidGlass;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dpr = MediaQuery.devicePixelRatioOf(context);

    final c = context.colors;
    final palettePrimary = c.primary;
    final paletteAccent = c.accent;
    final effectiveRefraction =
        (widget.refraction ?? config.refraction).clamp(0.0, 1.5);
    final isClear = config.clarity == LiquidGlassClarity.clear;

    // Crystal-clear base tint — intentionally transparent, never muddy frosted.
    final baseTint = widget.tintColor ??
        (isDark ? const Color(0xFF121318) : const Color(0xFFFFFFFF));
    final defaultAlpha = isClear
        ? (isDark ? 0.22 : 0.32)
        : (isDark ? 0.52 : 0.62);
    final alpha = (widget.tintOpacity ?? defaultAlpha).clamp(0.0, 0.90);

    final canRunShader = widget.useBackdropShader &&
        config.gpuRefraction &&
        LiquidGlassShaderCache.isGpuRefractionAvailable;

    if (canRunShader) {
      _scheduleMeasure();
    }

    final activeRect = widget.globalRectOverride ?? _globalRect;
    final useShaderNow = canRunShader && activeRect != null;
    final resolvedRadius = _effectiveCornerRadius(
      widget.borderRadius,
      activeRect?.size,
    );

    Widget surface;
    if (useShaderNow) {
      final shader = LiquidGlassShaderCache.createShader();
      if (shader != null) {
        final r = activeRect;
        // Uniform indices 0..1 are auto-bound to uSize by Impeller.
        shader
          ..setFloat(2, r.left * dpr)
          ..setFloat(3, r.top * dpr)
          ..setFloat(4, r.width * dpr)
          ..setFloat(5, r.height * dpr)
          ..setFloat(6, resolvedRadius * dpr)
          ..setFloat(7, effectiveRefraction)
          ..setFloat(8, widget.chromatic * effectiveRefraction)
          ..setFloat(9, widget.magnify.clamp(0.0, 0.45))
          ..setFloat(10, baseTint.r)
          ..setFloat(11, baseTint.g)
          ..setFloat(12, baseTint.b)
          ..setFloat(13, alpha)
          ..setFloat(14, isDark ? 1.0 : 0.0)
          ..setFloat(15, widget.specular);

        surface = ClipRRect(
          borderRadius: widget.borderRadius,
          child: BackdropFilter(
            filter: ui.ImageFilter.shader(shader),
            child: CustomPaint(
              foregroundPainter: _LiquidGlassRimPainter(
                borderRadius: widget.borderRadius,
                isDark: isDark,
                specular: widget.specular,
                chromatic: widget.chromatic * effectiveRefraction,
                rimOpacity: 0.78,
                accentPrimary: palettePrimary,
                accentSecondary: paletteAccent,
              ),
              child: Padding(
                padding: widget.padding ?? EdgeInsets.zero,
                child: widget.child,
              ),
            ),
          ),
        );
      } else {
        surface = _buildLiteGlass(
          isDark: isDark,
          baseTint: baseTint,
          alpha: alpha,
          refraction: effectiveRefraction,
          accentPrimary: palettePrimary,
          accentSecondary: paletteAccent,
        );
      }
    } else {
      surface = _buildLiteGlass(
        isDark: isDark,
        baseTint: baseTint,
        alpha: alpha,
        refraction: effectiveRefraction,
        accentPrimary: palettePrimary,
        accentSecondary: paletteAccent,
      );
    }

    if (widget.showShadow) {
      surface = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
              blurRadius: 22,
              spreadRadius: -2,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: surface,
      );
    }

    if (widget.width != null || widget.height != null) {
      surface = SizedBox(
        width: widget.width,
        height: widget.height,
        child: surface,
      );
    }

    return surface;
  }

  Widget _buildLiteGlass({
    required bool isDark,
    required Color baseTint,
    required double alpha,
    required double refraction,
    required Color accentPrimary,
    required Color accentSecondary,
  }) {
    // Zero-shader optical crystal glass: crisp specular sheen + subtle depth
    // gradient, zero BackdropFilter blur overhead.
    final topHighlight = Colors.white.withValues(
      alpha: isDark ? (0.11 + 0.05 * refraction) : (0.48 + 0.12 * refraction),
    );
    final midTint = baseTint.withValues(
      alpha: (alpha + (isDark ? 0.24 : 0.14)).clamp(0.0, 0.88),
    );
    final bottomTint = baseTint.withValues(
      alpha: (alpha + (isDark ? 0.34 : 0.06)).clamp(0.0, 0.92),
    );

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: CustomPaint(
        foregroundPainter: _LiquidGlassRimPainter(
          borderRadius: widget.borderRadius,
          isDark: isDark,
          specular: widget.specular,
          chromatic: widget.chromatic * refraction,
          rimOpacity: 0.92,
          accentPrimary: accentPrimary,
          accentSecondary: accentSecondary,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.24, 1.0],
              colors: [
                Color.alphaBlend(topHighlight, midTint),
                midTint,
                bottomTint,
              ],
            ),
          ),
          child: Padding(
            padding: widget.padding ?? EdgeInsets.zero,
            child: widget.child,
          ),
        ),
      ),
    );
  }

  double _effectiveCornerRadius(BorderRadius br, Size? size) {
    final maxR = math.max(
      math.max(br.topLeft.x, br.topRight.x),
      math.max(br.bottomLeft.x, br.bottomRight.x),
    );
    if (size == null) return maxR.clamp(1.0, 48.0);
    return maxR.clamp(1.0, math.min(size.width, size.height) * 0.5);
  }
}

/// Paints Apple Liquid Glass's signature two-light opposing specular rim
/// (bright top-left arc + palette-reactive caustic bottom-right bounce).
class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter({
    required this.borderRadius,
    required this.isDark,
    required this.specular,
    required this.chromatic,
    required this.rimOpacity,
    required this.accentPrimary,
    required this.accentSecondary,
  });

  final BorderRadius borderRadius;
  final bool isDark;
  final double specular;
  final double chromatic;
  final double rimOpacity;
  final Color accentPrimary;
  final Color accentSecondary;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || specular <= 0.01) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(0.6);

    final brightAlpha =
        ((isDark ? 0.56 : 0.86) * specular * rimOpacity).clamp(0.0, 1.0);
    final bounceAlpha =
        ((isDark ? 0.36 : 0.48) * specular * rimOpacity).clamp(0.0, 1.0);
    final sideAlpha =
        ((isDark ? 0.12 : 0.18) * specular * rimOpacity).clamp(0.0, 1.0);

    final primaryTint = Color.lerp(Colors.white, accentPrimary, 0.36)!;
    final bounceTint = Color.lerp(Colors.white, accentSecondary, 0.45)!;

    // Primary diagonal two-light specular border tinted subtly with palette.
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.28, 0.52, 0.78, 1.0],
        colors: [
          primaryTint.withValues(alpha: brightAlpha),
          Colors.white.withValues(alpha: sideAlpha),
          accentPrimary.withValues(alpha: sideAlpha * 0.65),
          Colors.white.withValues(alpha: sideAlpha * 1.05),
          bounceTint.withValues(alpha: bounceAlpha),
        ],
      ).createShader(rect);

    canvas.drawRRect(rrect, rimPaint);

    // Palette-reactive chromatic inner caustic edge when refraction is active.
    if (chromatic > 0.08) {
      final innerRRect = rrect.deflate(1.0);
      final chromaAlpha = (0.24 * chromatic * rimOpacity).clamp(0.0, 0.42);
      final chromaPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            accentPrimary.withValues(alpha: chromaAlpha),
            Colors.transparent,
            accentSecondary.withValues(alpha: chromaAlpha * 0.9),
          ],
        ).createShader(rect);
      canvas.drawRRect(innerRRect, chromaPaint);
    }
  }

  @override
  bool shouldRepaint(_LiquidGlassRimPainter old) =>
      old.borderRadius != borderRadius ||
      old.isDark != isDark ||
      old.specular != specular ||
      old.chromatic != chromatic ||
      old.rimOpacity != rimOpacity ||
      old.accentPrimary != accentPrimary ||
      old.accentSecondary != accentSecondary;
}

/// Circular Apple Liquid Glass action button (e.g., top header Search/Back/Settings),
/// automatically rendering a standard IconButton in Classic mode.
class LiquidGlassIconButton extends StatelessWidget {
  const LiquidGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 40,
    this.iconSize = 21,
    this.iconColor,
    this.useBackdropShader = false,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? iconColor;
  final bool useBackdropShader;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = iconColor ?? c.foreground;

    if (!context.isLiquidGlass) {
      return IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, size: iconSize + 2, color: fg),
      );
    }

    final btn = BouncyTap(
      haptic: true,
      onTap: onPressed,
      child: LiquidGlassSurface(
        width: size,
        height: size,
        borderRadius: BorderRadius.circular(999),
        useBackdropShader: useBackdropShader,
        showShadow: false,
        specular: 1.05,
        child: Center(
          child: Icon(icon, size: iconSize, color: fg),
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// Shows a bottom sheet wrapped in an optical [LiquidGlassSurface] when Liquid
/// Glass mode is enabled, and preserves the standard solid modal sheet in
/// Classic mode.
Future<T?> showLiquidGlassModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  double borderRadius = 28,
}) {
  final c = context.colors;
  final isLiquid = context.isLiquidGlass;
  final isDark = Theme.of(context).brightness == Brightness.dark;

  if (!isLiquid) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      backgroundColor: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(borderRadius)),
      ),
      builder: builder,
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.56 : 0.34),
    elevation: 0,
    builder: (sheetCtx) {
      final radius = BorderRadius.vertical(top: Radius.circular(borderRadius));
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: LiquidGlassSurface(
          borderRadius: radius,
          tintColor: isDark ? const Color(0xFF101218) : const Color(0xFFF9F9FC),
          tintOpacity: isDark ? 0.58 : 0.72,
          chromatic: 0.65,
          specular: 1.15,
          useBackdropShader: true,
          showShadow: true,
          child: Material(
            type: MaterialType.transparency,
            child: builder(sheetCtx),
          ),
        ),
      );
    },
  );
}

