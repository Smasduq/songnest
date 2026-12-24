import 'package:flutter/material.dart';

/// Selectable visual color palettes for Songnest Android.
/// Keeps the original monochrome `classic` theme alongside 4 fresh, vibrant
/// palettes tuned for both Light and Dark modes.
enum SongnestPalette {
  sunsetCoral(
    storageKey: 'sunset_coral',
    label: 'Sunset Coral',
    swatchPrimary: Color(0xFFFF6B4A),
    swatchAccent: Color(0xFFFFB84D),
  ),
  mintWave(
    storageKey: 'mint_wave',
    label: 'Mint Wave',
    swatchPrimary: Color(0xFF2EE6A6),
    swatchAccent: Color(0xFF38BDF8),
  ),
  berryPop(
    storageKey: 'berry_pop',
    label: 'Berry Pop',
    swatchPrimary: Color(0xFFF43F8E),
    swatchAccent: Color(0xFFA855F7),
  ),
  matchaCream(
    storageKey: 'matcha_cream',
    label: 'Matcha Cream',
    swatchPrimary: Color(0xFF84CC16),
    swatchAccent: Color(0xFFF59E0B),
  ),
  classic(
    storageKey: 'classic',
    label: 'Classic',
    swatchPrimary: Color(0xFF1B1A20),
    swatchAccent: Color(0xFF9795A2),
  );

  const SongnestPalette({
    required this.storageKey,
    required this.label,
    required this.swatchPrimary,
    required this.swatchAccent,
  });

  final String storageKey;
  final String label;
  final Color swatchPrimary;
  final Color swatchAccent;

  static SongnestPalette fromStorage(String? raw) {
    for (final p in values) {
      if (p.storageKey == raw) return p;
    }
    return SongnestPalette.sunsetCoral;
  }
}

/// Songnest design tokens supporting Classic OKLCH monochrome + vibrant color
/// palettes + optional dynamic artwork accenting + playful motion flag.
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
    required this.accent,
    required this.destructive,
    required this.destructiveForeground,
    required this.glassTint,
    required this.subtleFill,
    this.playfulMotion = true,
  });

  final Color background;
  final Color card;
  final Color foreground;
  final Color muted;
  final Color mutedForeground;
  final Color border;
  final Color primary;
  final Color primaryForeground;
  final Color accent;
  final Color destructive;
  final Color destructiveForeground;
  final Color glassTint;
  final Color subtleFill;
  final bool playfulMotion;

  static const SongnestColors light = SongnestColors(
    background: Color(0xFFFAF9F7),
    card: Color(0xFFFFFFFF),
    foreground: Color(0xFF1B1A20),
    muted: Color(0xFFF3F2EF),
    mutedForeground: Color(0xFF777582),
    border: Color(0xFFDCDAD5),
    primary: Color(0xFF1B1A20),
    primaryForeground: Color(0xFFFAFAFA),
    accent: Color(0xFF6B6A75),
    destructive: Color(0xFFD93829),
    destructiveForeground: Color(0xFFFAFAFA),
    glassTint: Color(0xB3FAF9F7),
    subtleFill: Color(0x0D1B1A20),
  );

  static const SongnestColors dark = SongnestColors(
    background: Color(0xFF0A0A0E),
    card: Color(0xFF17161C),
    foreground: Color(0xFFF4F3F0),
    muted: Color(0xFF24232B),
    mutedForeground: Color(0xFF9795A2),
    border: Color(0xFF32313B),
    primary: Color(0xFFF4F3F0),
    primaryForeground: Color(0xFF17161C),
    accent: Color(0xFFB5B3C0),
    destructive: Color(0xFF9E2B25),
    destructiveForeground: Color(0xFFFAFAFA),
    glassTint: Color(0xB30A0A0E),
    subtleFill: Color(0x12F4F3F0),
  );

  static const SongnestColors amoled = SongnestColors(
    background: Color(0xFF000000),
    card: Color(0xFF09090C),
    foreground: Color(0xFFF6F5F2),
    muted: Color(0xFF121217),
    mutedForeground: Color(0xFF9795A2),
    border: Color(0xFF1E1E26),
    primary: Color(0xFFF6F5F2),
    primaryForeground: Color(0xFF000000),
    accent: Color(0xFFB5B3C0),
    destructive: Color(0xFFE5484D),
    destructiveForeground: Color(0xFFFFFFFF),
    glassTint: Color(0xCC000000),
    subtleFill: Color(0x14FFFFFF),
  );

  static SongnestColors forPalette(
    SongnestPalette palette,
    Brightness brightness, {
    Color? dynamicPrimary,
    Color? dynamicAccent,
    bool playfulMotion = true,
    bool amoledMode = false,
  }) {
    final isDark = brightness == Brightness.dark;
    SongnestColors base = switch (palette) {
      SongnestPalette.classic => isDark ? (amoledMode ? amoled : dark) : light,
      SongnestPalette.sunsetCoral => isDark
          ? const SongnestColors(
              background: Color(0xFF130D16),
              card: Color(0xFF1F1624),
              foreground: Color(0xFFFFF7F2),
              muted: Color(0xFF2D2034),
              mutedForeground: Color(0xFFB9A6BE),
              border: Color(0xFF3E2D46),
              primary: Color(0xFFFF6B4A),
              primaryForeground: Color(0xFF1B0B08),
              accent: Color(0xFFFFB84D),
              destructive: Color(0xFFE5484D),
              destructiveForeground: Color(0xFFFFFFFF),
              glassTint: Color(0xC0130D16),
              subtleFill: Color(0x18FF8A65),
            )
          : const SongnestColors(
              background: Color(0xFFFFF8F4),
              card: Color(0xFFFFFFFF),
              foreground: Color(0xFF231624),
              muted: Color(0xFFFCEEE7),
              mutedForeground: Color(0xFF7A6373),
              border: Color(0xFFF0D8CE),
              primary: Color(0xFFE85232),
              primaryForeground: Color(0xFFFFFFFF),
              accent: Color(0xFFF59E0B),
              destructive: Color(0xFFD93829),
              destructiveForeground: Color(0xFFFFFFFF),
              glassTint: Color(0xC8FFF8F4),
              subtleFill: Color(0x14E85232),
            ),
      SongnestPalette.mintWave => isDark
          ? const SongnestColors(
              background: Color(0xFF0A1316),
              card: Color(0xFF132026),
              foreground: Color(0xFFF0FDF9),
              muted: Color(0xFF1D3038),
              mutedForeground: Color(0xFF93B3BC),
              border: Color(0xFF28414B),
              primary: Color(0xFF2EE6A6),
              primaryForeground: Color(0xFF062018),
              accent: Color(0xFF38BDF8),
              destructive: Color(0xFFE5484D),
              destructiveForeground: Color(0xFFFFFFFF),
              glassTint: Color(0xC00A1316),
              subtleFill: Color(0x162EE6A6),
            )
          : const SongnestColors(
              background: Color(0xFFF4FCFA),
              card: Color(0xFFFFFFFF),
              foreground: Color(0xFF0E2228),
              muted: Color(0xFFE3F5F0),
              mutedForeground: Color(0xFF53757E),
              border: Color(0xFFC8E6DE),
              primary: Color(0xFF0E9F72),
              primaryForeground: Color(0xFFFFFFFF),
              accent: Color(0xFF0284C7),
              destructive: Color(0xFFD93829),
              destructiveForeground: Color(0xFFFFFFFF),
              glassTint: Color(0xC8F4FCFA),
              subtleFill: Color(0x140E9F72),
            ),
      SongnestPalette.berryPop => isDark
          ? const SongnestColors(
              background: Color(0xFF110E1B),
              card: Color(0xFF1C172B),
              foreground: Color(0xFFFDF4FF),
              muted: Color(0xFF2A2240),
              mutedForeground: Color(0xFFB3A6CE),
              border: Color(0xFF3B3156),
              primary: Color(0xFFF43F8E),
              primaryForeground: Color(0xFFFFFFFF),
              accent: Color(0xFFA855F7),
              destructive: Color(0xFFE5484D),
              destructiveForeground: Color(0xFFFFFFFF),
              glassTint: Color(0xC0110E1B),
              subtleFill: Color(0x18F43F8E),
            )
          : const SongnestColors(
              background: Color(0xFFFDF6FA),
              card: Color(0xFFFFFFFF),
              foreground: Color(0xFF221329),
              muted: Color(0xFFF9E6F1),
              mutedForeground: Color(0xFF7B5D84),
              border: Color(0xFFECCDE0),
              primary: Color(0xFFDB2777),
              primaryForeground: Color(0xFFFFFFFF),
              accent: Color(0xFF9333EA),
              destructive: Color(0xFFD93829),
              destructiveForeground: Color(0xFFFFFFFF),
              glassTint: Color(0xC8FDF6FA),
              subtleFill: Color(0x14DB2777),
            ),
      SongnestPalette.matchaCream => isDark
          ? const SongnestColors(
              background: Color(0xFF111510),
              card: Color(0xFF1B2118),
              foreground: Color(0xFFF8FAEE),
              muted: Color(0xFF273023),
              mutedForeground: Color(0xFFA8B69F),
              border: Color(0xFF374332),
              primary: Color(0xFF9AE038),
              primaryForeground: Color(0xFF141E08),
              accent: Color(0xFFF59E0B),
              destructive: Color(0xFFE5484D),
              destructiveForeground: Color(0xFFFFFFFF),
              glassTint: Color(0xC0111510),
              subtleFill: Color(0x169AE038),
            )
          : const SongnestColors(
              background: Color(0xFFFAF7F0),
              card: Color(0xFFFFFFFF),
              foreground: Color(0xFF1E261A),
              muted: Color(0xFFEEF1E2),
              mutedForeground: Color(0xFF66735D),
              border: Color(0xFFDCE2CC),
              primary: Color(0xFF5D9C12),
              primaryForeground: Color(0xFFFFFFFF),
              accent: Color(0xFFD97706),
              destructive: Color(0xFFD93829),
              destructiveForeground: Color(0xFFFFFFFF),
              glassTint: Color(0xC8FAF7F0),
              subtleFill: Color(0x145D9C12),
            ),
    };

    if (isDark && amoledMode && palette != SongnestPalette.classic) {
      base = base.copyWith(
        background: const Color(0xFF000000),
        card: const Color(0xFF09090C),
        muted: const Color(0xFF121217),
        border: const Color(0xFF1E1E26),
        glassTint: const Color(0xCC000000),
      );
    }

    if (dynamicPrimary != null) {
      final adjusted = _ensureReadable(dynamicPrimary, isDark: isDark);
      final onPrimary = adjusted.computeLuminance() > 0.45
          ? const Color(0xFF141318)
          : const Color(0xFFFFFFFF);
      base = base.copyWith(
        primary: adjusted,
        primaryForeground: onPrimary,
        accent: dynamicAccent != null
            ? _ensureReadable(dynamicAccent, isDark: isDark)
            : base.accent,
      );
    }

    return base.copyWith(playfulMotion: playfulMotion);
  }

  static Color _ensureReadable(Color c, {required bool isDark}) {
    final hsl = HSLColor.fromColor(c);
    final lightness = isDark
        ? hsl.lightness.clamp(0.56, 0.74)
        : hsl.lightness.clamp(0.34, 0.50);
    final saturation = hsl.saturation.clamp(0.45, 0.90);
    return hsl.withLightness(lightness).withSaturation(saturation).toColor();
  }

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
    Color? accent,
    Color? destructive,
    Color? destructiveForeground,
    Color? glassTint,
    Color? subtleFill,
    bool? playfulMotion,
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
      accent: accent ?? this.accent,
      destructive: destructive ?? this.destructive,
      destructiveForeground:
          destructiveForeground ?? this.destructiveForeground,
      glassTint: glassTint ?? this.glassTint,
      subtleFill: subtleFill ?? this.subtleFill,
      playfulMotion: playfulMotion ?? this.playfulMotion,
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
      accent: Color.lerp(accent, other.accent, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      destructiveForeground:
          Color.lerp(destructiveForeground, other.destructiveForeground, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      subtleFill: Color.lerp(subtleFill, other.subtleFill, t)!,
      playfulMotion: t < 0.5 ? playfulMotion : other.playfulMotion,
    );
  }
}

class SongnestTheme {
  static ThemeData light({
    SongnestPalette palette = SongnestPalette.classic,
    Color? dynamicPrimary,
    Color? dynamicAccent,
    bool playfulMotion = true,
  }) =>
      _build(
        Brightness.light,
        SongnestColors.forPalette(
          palette,
          Brightness.light,
          dynamicPrimary: dynamicPrimary,
          dynamicAccent: dynamicAccent,
          playfulMotion: playfulMotion,
        ),
      );

  static ThemeData dark({
    SongnestPalette palette = SongnestPalette.classic,
    Color? dynamicPrimary,
    Color? dynamicAccent,
    bool playfulMotion = true,
    bool amoled = false,
  }) =>
      _build(
        Brightness.dark,
        SongnestColors.forPalette(
          palette,
          Brightness.dark,
          dynamicPrimary: dynamicPrimary,
          dynamicAccent: dynamicAccent,
          playfulMotion: playfulMotion,
          amoledMode: amoled,
        ),
      );

  static ThemeData _build(Brightness brightness, SongnestColors c) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.primary,
      onPrimary: c.primaryForeground,
      secondary: c.accent,
      onSecondary: c.primaryForeground,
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

  bool get playfulMotion => colors.playfulMotion && !reduceMotion;
}
