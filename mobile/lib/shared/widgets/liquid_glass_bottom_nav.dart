import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../core/theme/songnest_theme.dart';
import 'liquid_glass.dart';

/// Descriptor for a tab item in [LiquidGlassBottomNav].
@immutable
class LiquidNavTab {
  const LiquidNavTab({
    required this.id,
    required this.label,
    required this.icon,
    this.activeIcon,
    this.thickenStroke = false,
  });

  final Object id;
  final String label;
  final IconData icon;
  final IconData? activeIcon;
  final bool thickenStroke;
}

/// Apple iOS 26-inspired floating Liquid Glass bottom navigation bar with
/// spring-driven touch-and-slide tab switching and a morphing refracting
/// glass droplet lens.
///
/// - At rest: sits as a clear optical glass capsule with a two-light specular
///   rim and a refined translucent selection platter under the active tab.
/// - On drag / slide (or tap transition): the platter lifts into a refractive
///   liquid glass droplet that follows the finger, stretches with velocity,
///   subtly magnifies icons beneath it, ticks haptically across tab boundaries,
///   and settles with spring physics onto the target tab.
class LiquidGlassBottomNav extends StatefulWidget {
  const LiquidGlassBottomNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelectIndex,
    this.slidingEnabled = true,
  });

  final List<LiquidNavTab> items;
  final int currentIndex;
  final ValueChanged<int> onSelectIndex;
  final bool slidingEnabled;

  @override
  State<LiquidGlassBottomNav> createState() => _LiquidGlassBottomNavState();
}

class _LiquidGlassBottomNavState extends State<LiquidGlassBottomNav>
    with TickerProviderStateMixin {
  late final AnimationController _posCtrl;
  late final AnimationController _lensCtrl;
  late final AnimationController _barScaleCtrl;

  final GlobalKey _barKey = GlobalKey();
  Offset? _barGlobalOrigin;

  bool _isDragging = false;
  double _dragVelocityNorm = 0.0; // normalized tab-widths / sec
  int _lastHapticIndex = -1;

  static const _springDesc = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 26.0,
  );

  int get _clampedCurrent =>
      widget.currentIndex.clamp(0, math.max(0, widget.items.length - 1));

  void _syncBarOrigin() {
    final ro = _barKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize && ro.attached) {
      final origin = ro.localToGlobal(Offset.zero);
      if (_barGlobalOrigin == null ||
          (_barGlobalOrigin!.dx - origin.dx).abs() > 0.5 ||
          (_barGlobalOrigin!.dy - origin.dy).abs() > 0.5) {
        _barGlobalOrigin = origin;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: _clampedCurrent.toDouble(),
    );
    _lensCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 260),
    );
    _barScaleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 240),
    );
    _lastHapticIndex = _clampedCurrent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncBarOrigin();
    });
  }

  @override
  void didUpdateWidget(covariant LiquidGlassBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _clampedCurrent.toDouble();
    if (!_isDragging && (target - _posCtrl.value).abs() > 0.001) {
      _animateToTab(_clampedCurrent, pulseLens: true);
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _lensCtrl.dispose();
    _barScaleCtrl.dispose();
    super.dispose();
  }

  void _animateToTab(
    int index, {
    double velocity = 0.0,
    bool pulseLens = false,
  }) {
    _syncBarOrigin();
    final target = index.clamp(0, widget.items.length - 1).toDouble();
    final reduceMotion = context.reduceMotion;
    if (reduceMotion) {
      _posCtrl.value = target;
      _lensCtrl.value = 0.0;
      _barScaleCtrl.value = 0.0;
      return;
    }

    final sim = SpringSimulation(
      _springDesc,
      _posCtrl.value,
      target,
      velocity,
    );
    _posCtrl.animateWith(sim);

    if (pulseLens) {
      _lensCtrl.forward(from: 0.0).then((_) {
        if (mounted && !_isDragging) {
          _lensCtrl.reverse();
        }
      });
    } else {
      _lensCtrl.reverse();
    }
    _barScaleCtrl.reverse();
  }

  double _localXToContinuousIndex(double localX, double innerWidth) {
    if (innerWidth <= 0 || widget.items.isEmpty) return 0.0;
    final slotWidth = innerWidth / widget.items.length;
    final raw = (localX - slotWidth * 0.5) / slotWidth;
    final maxIdx = (widget.items.length - 1).toDouble();
    // Soft rubber-band resistance past the ends of the capsule.
    if (raw < 0) return raw * 0.22;
    if (raw > maxIdx) return maxIdx + (raw - maxIdx) * 0.22;
    return raw;
  }

  void _handleDragStart(DragStartDetails details, double innerWidth) {
    if (!widget.slidingEnabled || widget.items.length < 2) return;
    _syncBarOrigin();
    _posCtrl.stop();
    setState(() {
      _isDragging = true;
      _dragVelocityNorm = 0.0;
    });
    _lensCtrl.forward();
    _barScaleCtrl.forward();
    final nextPos = _localXToContinuousIndex(
      details.localPosition.dx - 6,
      innerWidth,
    );
    _posCtrl.value = nextPos;
    final nearest = nextPos.round().clamp(0, widget.items.length - 1);
    _lastHapticIndex = nearest;
    HapticFeedback.selectionClick();
  }

  void _handleDragUpdate(DragUpdateDetails details, double innerWidth) {
    if (!_isDragging || widget.items.isEmpty) return;
    final slotWidth = innerWidth / widget.items.length;
    final nextPos = _localXToContinuousIndex(
      details.localPosition.dx - 6,
      innerWidth,
    );
    _posCtrl.value = nextPos;

    final instVel = slotWidth > 0 ? (details.delta.dx / slotWidth) * 60.0 : 0.0;
    setState(() {
      _dragVelocityNorm =
          (_dragVelocityNorm * 0.65 + instVel * 0.35).clamp(-8.0, 8.0);
    });

    final nearest = nextPos.round().clamp(0, widget.items.length - 1);
    if (nearest != _lastHapticIndex) {
      _lastHapticIndex = nearest;
      HapticFeedback.selectionClick();
    }
  }

  void _handleDragEnd(DragEndDetails details, double innerWidth) {
    if (!_isDragging) return;
    final slotWidth = innerWidth / math.max(1, widget.items.length);
    final flingVel = slotWidth > 0
        ? (details.velocity.pixelsPerSecond.dx / slotWidth).clamp(-10.0, 10.0)
        : 0.0;

    // Project slightly forward using fling momentum for natural flick switching.
    final projected = _posCtrl.value + flingVel * 0.065;
    final targetIndex = projected.round().clamp(0, widget.items.length - 1);

    setState(() {
      _isDragging = false;
      _dragVelocityNorm = 0.0;
    });

    _animateToTab(targetIndex, velocity: flingVel * 0.35);
    if (targetIndex != widget.currentIndex) {
      HapticFeedback.lightImpact();
      widget.onSelectIndex(targetIndex);
    }
  }

  void _handleDragCancel() {
    if (!_isDragging) return;
    setState(() {
      _isDragging = false;
      _dragVelocityNorm = 0.0;
    });
    _animateToTab(_clampedCurrent);
  }

  void _handleTapSlot(int index) {
    if (index == widget.currentIndex) {
      HapticFeedback.selectionClick();
      _animateToTab(index, pulseLens: true);
      return;
    }
    HapticFeedback.selectionClick();
    _animateToTab(index, pulseLens: true);
    widget.onSelectIndex(index);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final config = context.liquidGlass;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final count = widget.items.length;
    if (count == 0) return const SizedBox.shrink();

    const outerHorizontalPad = 6.0;
    const outerVerticalPad = 5.0;
    const barHeight = 66.0;

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
        child: AnimatedBuilder(
          animation: Listenable.merge([_posCtrl, _lensCtrl, _barScaleCtrl]),
          builder: (context, _) {
            final barScale = 1.0 + _barScaleCtrl.value * 0.028;
            final lensLift = _lensCtrl.value;
            final pos = _posCtrl.value;

            // Dynamic liquid stretch proportional to drag velocity.
            final speedFactor =
                (_dragVelocityNorm.abs() / 6.0).clamp(0.0, 1.0);
            final stretchX =
                1.0 + lensLift * 0.10 + (_isDragging ? speedFactor * 0.16 : 0.0);
            final stretchY =
                1.0 + lensLift * 0.10 - (_isDragging ? speedFactor * 0.06 : 0.0);

            return Transform.scale(
              scale: barScale,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final totalWidth = constraints.maxWidth;
                  final innerWidth =
                      math.max(0.0, totalWidth - outerHorizontalPad * 2);
                  final slotWidth = innerWidth / count;
                  final pillHeight = barHeight - outerVerticalPad * 2;
                  final pillLeft = outerHorizontalPad + pos * slotWidth;

                  final dropletLeft = pillLeft - 4;
                  final dropletTop = outerVerticalPad - 4;
                  final dropletW = slotWidth + 8;
                  final dropletH = pillHeight + 8;

                  // Zero-frame-lag global rect for the sliding optical droplet.
                  final dropletGlobalRect = _barGlobalOrigin != null
                      ? Rect.fromLTWH(
                          _barGlobalOrigin!.dx + dropletLeft,
                          _barGlobalOrigin!.dy + dropletTop,
                          dropletW,
                          dropletH,
                        )
                      : null;

                  final dropletRefraction =
                      (config.refraction * 1.35).clamp(0.25, 1.5);

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: widget.slidingEnabled
                        ? (d) => _handleDragStart(d, innerWidth)
                        : null,
                    onHorizontalDragUpdate: widget.slidingEnabled
                        ? (d) => _handleDragUpdate(d, innerWidth)
                        : null,
                    onHorizontalDragEnd: widget.slidingEnabled
                        ? (d) => _handleDragEnd(d, innerWidth)
                        : null,
                    onHorizontalDragCancel:
                        widget.slidingEnabled ? _handleDragCancel : null,
                    child: SizedBox(
                      key: _barKey,
                      height: barHeight,
                      child: LiquidGlassSurface(
                        borderRadius: BorderRadius.circular(999),
                        tintColor: isDark
                            ? const Color(0xFF14151B)
                            : const Color(0xFFF7F7FA),
                        tintOpacity: isDark ? 0.24 : 0.38,
                        chromatic: 0.65,
                        specular: 1.15,
                        useBackdropShader: true,
                        showShadow: true,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // Resting translucent glass platter (behind icons)
                            if (lensLift < 0.98)
                              Positioned(
                                left: pillLeft,
                                top: outerVerticalPad,
                                width: slotWidth,
                                height: pillHeight,
                                child: IgnorePointer(
                                  child: Opacity(
                                    opacity: (1.0 - lensLift * 0.88)
                                        .clamp(0.0, 1.0),
                                    child: _RestingGlassPlatter(
                                      isDark: isDark,
                                      accent: c.primary,
                                    ),
                                  ),
                                ),
                              ),

                            // Tab icons & labels (optically react as lens glides over them)
                            Positioned.fill(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: outerHorizontalPad,
                                  vertical: outerVerticalPad,
                                ),
                                child: Row(
                                  children: [
                                    for (var i = 0; i < count; i++)
                                      Expanded(
                                        child: _LiquidNavTabSlot(
                                          tab: widget.items[i],
                                          selected: i == _clampedCurrent,
                                          proximity: (1.0 - (pos - i).abs())
                                              .clamp(0.0, 1.0),
                                          lensLift: lensLift,
                                          isDark: isDark,
                                          activeColor: c.primary,
                                          onTap: () => _handleTapSlot(i),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),

                            // Active morphing refracting liquid droplet (sits above icons during slide!)
                            if (lensLift > 0.02)
                              Positioned(
                                left: dropletLeft,
                                top: dropletTop,
                                width: dropletW,
                                height: dropletH,
                                child: IgnorePointer(
                                  child: Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.diagonal3Values(
                                      stretchX,
                                      stretchY,
                                      1.0,
                                    ),
                                    child: Opacity(
                                      opacity: lensLift.clamp(0.0, 1.0),
                                      child: LiquidGlassSurface(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        globalRectOverride: dropletGlobalRect,
                                        tintColor: Colors.white,
                                        tintOpacity: isDark ? 0.04 : 0.08,
                                        refraction: dropletRefraction,
                                        chromatic: 1.35,
                                        magnify: 0.34 * lensLift,
                                        specular: 1.65,
                                        useBackdropShader: true,
                                        showShadow: false,
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Soft translucent glass pill under the active tab at rest (matching iOS 26
/// `UITabBar`'s resting selection platter).
class _RestingGlassPlatter extends StatelessWidget {
  const _RestingGlassPlatter({
    required this.isDark,
    required this.accent,
  });

  final bool isDark;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? [
                  Colors.white.withValues(alpha: 0.17),
                  Colors.white.withValues(alpha: 0.08),
                ]
              : [
                  Colors.white.withValues(alpha: 0.78),
                  accent.withValues(alpha: 0.08),
                ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.20 : 0.70),
          width: 0.9,
        ),
      ),
    );
  }
}

class _LiquidNavTabSlot extends StatelessWidget {
  const _LiquidNavTabSlot({
    required this.tab,
    required this.selected,
    required this.proximity,
    required this.lensLift,
    required this.isDark,
    required this.activeColor,
    required this.onTap,
  });

  final LiquidNavTab tab;
  final bool selected;
  final double proximity;
  final double lensLift;
  final bool isDark;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inactiveColor =
        isDark ? const Color(0xFFF2F2F7) : const Color(0xFF1C1C1E);
    final highlightAmount = math.max(selected ? 1.0 : 0.0, proximity);
    final fgColor = Color.lerp(inactiveColor, activeColor, highlightAmount)!;

    // Subtle optical magnification of the icon & label under the sliding droplet.
    final magnifyScale = 1.0 + proximity * lensLift * 0.14;

    final iconShadows = <Shadow>[
      if (tab.thickenStroke) ...[
        Shadow(color: fgColor, offset: const Offset(0.45, 0)),
        Shadow(color: fgColor, offset: const Offset(-0.45, 0)),
        Shadow(color: fgColor, offset: const Offset(0, 0.45)),
        Shadow(color: fgColor, offset: const Offset(0, -0.45)),
      ],
      if (isDark)
        Shadow(
          color: Colors.black.withValues(alpha: 0.45),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Transform.scale(
          scale: magnifyScale,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? (tab.activeIcon ?? tab.icon) : tab.icon,
                size: 24,
                color: fgColor,
                shadows: iconShadows,
              ),
              const SizedBox(height: 2),
              Text(
                tab.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight:
                      highlightAmount > 0.5 ? FontWeight.w800 : FontWeight.w600,
                  letterSpacing: -0.1,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
