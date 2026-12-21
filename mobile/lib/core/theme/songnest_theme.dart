import 'package:flutter/material.dart';

/// Songnest OKLCH-matched design tokens mirroring `web/src/index.css`.
@immutable
class SongnestColors extends ThemeExtension<SongnestColors> {
  const SongnestColors({
    required this.background,
    required this.card,
    required this.foreground,
    required this.muted,
    required this.mutedForeground,
    required this.border,
    required this.primary,
    required this.primaryForeground,
    required this.destructive,
    required this.destructiveForeground,
    required this.glassTint,
    required this.subtleFill,
  });

  final Color background;
  final Color card;
  final Color foreground;
  final Color muted;
  final Color mutedForeground;
  final Color border;
  final Color primary;
  final Color primaryForeground;
  final Color destructive;
  final Color destructiveForeground;
  final Color glassTint;
  final Color subtleFill;

  static const SongnestColors light = SongnestColors(
    background: Color(0xFFFAF9F7), // oklch(0.985 0.002 85)
    card: Color(0xFFFFFFFF),
    foreground: Color(0xFF1B1A20), // oklch(0.18 0.01 285)
    muted: Color(0xFFF3F2EF),
    mutedForeground: Color(0xFF777582), // oklch(0.55 0.015 285)
    border: Color(0xFFDCDAD5),
    primary: Color(0xFF1B1A20),
    primaryForeground: Color(0xFFFAFAFA),
    destructive: Color(0xFFD93829),
    destructiveForeground: Color(0xFFFAFAFA),
    glassTint: Color(0xB3FAF9F7),
    subtleFill: Color(0x0D1B1A20),
  );

  static const SongnestColors dark = SongnestColors(
    background: Color(0xFF0A0A0E), // oklch(0.12 0.01 285)
    card: Color(0xFF17161C), // oklch(0.18 0.01 285)
    foreground: Color(0xFFF4F3F0), // oklch(0.96 0.005 85)
    muted: Color(0xFF24232B), // oklch(0.25 0.01 285)
    mutedForeground: Color(0xFF9795A2), // oklch(0.65 0.015 285)
    border: Color(0xFF32313B), // oklch(0.28 0.01 285)
    primary: Color(0xFFF4F3F0),
    primaryForeground: Color(0xFF17161C),
    destructive: Color(0xFF9E2B25),
    destructiveForeground: Color(0xFFFAFAFA),
    glassTint: Color(0xB30A0A0E),
    subtleFill: Color(0x12F4F3F0),
  );

  @override
  SongnestColors copyWith({
    Color? background,
    Color? card,
    Color? foreground,
    Color? muted,
    Color? mutedForeground,
    Color? border,
    Color? primary,
    Color? primaryForeground,
    Color? destructive,
    Color? destructiveForeground,
    Color? glassTint,
    Color? subtleFill,
  }) {
    return SongnestColors(
      background: background ?? this.background,
      card: card ?? this.card,
      foreground: foreground ?? this.foreground,
      muted: muted ?? this.muted,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      border: border ?? this.border,
      primary: primary ?? this.primary,
      primaryForeground: primaryForeground ?? this.primaryForeground,
      destructive: destructive ?? this.destructive,
      destructiveForeground:
          destructiveForeground ?? this.destructiveForeground,
      glassTint: glassTint ?? this.glassTint,
      subtleFill: subtleFill ?? this.subtleFill,
    );
  }

  @override
  SongnestColors lerp(ThemeExtension<SongnestColors>? other, double t) {
    if (other is! SongnestColors) return this;
    return SongnestColors(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      mutedForeground: Color.lerp(mutedForeground, other.mutedForeground, t)!,
      border: Color.lerp(border, other.border, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryForeground:
          Color.lerp(primaryForeground, other.primaryForeground, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      destructiveForeground:
          Color.lerp(destructiveForeground, other.destructiveForeground, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      subtleFill: Color.lerp(subtleFill, other.subtleFill, t)!,
    );
  }
}

class SongnestTheme {
  static ThemeData light() => _build(Brightness.light, SongnestColors.light);
  static ThemeData dark() => _build(Brightness.dark, SongnestColors.dark);

  static ThemeData _build(Brightness brightness, SongnestColors c) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.primary,
      onPrimary: c.primaryForeground,
      secondary: c.muted,
      onSecondary: c.foreground,
      error: c.destructive,
      onError: c.destructiveForeground,
      surface: c.card,
      onSurface: c.foreground,
      outline: c.border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.background,
      cardColor: c.card,
      dividerColor: c.border,
      splashFactory: InkSparkle.splashFactory,
      extensions: [c],
      textTheme: Typography.material2021().black.apply(
            bodyColor: c.foreground,
            displayColor: c.foreground,
          ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: c.foreground,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.card.withValues(alpha: 0.7),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: c.border.withValues(alpha: 0.6)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: c.border.withValues(alpha: 0.6)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: c.primary.withValues(alpha: 0.8)),
        ),
      ),
    );
  }
}

extension SongnestThemeX on BuildContext {
  SongnestColors get colors =>
      Theme.of(this).extension<SongnestColors>() ?? SongnestColors.dark;

  bool get reduceMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;
}
