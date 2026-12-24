import 'package:flutter/material.dart';

/// The 4 distinct Android home screen widget layouts shipped with Songnest.
enum HomeWidgetStyle {
  compact(
    id: 'compact',
    label: 'Compact Pill',
    sizeLabel: '4×1',
    subtitle: 'Sleek horizontal bar with cover art and quick transport controls',
    providerClass: 'com.songnest.app.widget.SongnestCompactWidgetProvider',
  ),
  aurora(
    id: 'aurora',
    label: 'Bento Deck',
    sizeLabel: '4×2',
    subtitle: 'Split art & up-next card with wavy progress and 2×2 tactile controls',
    providerClass: 'com.songnest.app.widget.SongnestAuroraWidgetProvider',
  ),
  vinyl(
    id: 'vinyl',
    label: 'Vinyl Disc',
    sizeLabel: '2×2',
    subtitle: 'Square spinning-record aesthetic with floating play controls',
    providerClass: 'com.songnest.app.widget.SongnestVinylWidgetProvider',
  ),
  glass(
    id: 'glass',
    label: 'Glass Studio',
    sizeLabel: '4×2',
    subtitle: 'Frosted translucent dock with hairline glow and studio controls',
    providerClass: 'com.songnest.app.widget.SongnestGlassWidgetProvider',
  );

  const HomeWidgetStyle({
    required this.id,
    required this.label,
    required this.sizeLabel,
    required this.subtitle,
    required this.providerClass,
  });

  final String id;
  final String label;
  final String sizeLabel;
  final String subtitle;
  final String providerClass;

  static HomeWidgetStyle fromId(String? raw) {
    for (final s in values) {
      if (s.id == raw) return s;
    }
    return HomeWidgetStyle.aurora;
  }
}

/// Surface & color treatment for home screen widgets.
enum HomeWidgetTheme {
  dynamicArt(
    id: 'dynamic_art',
    label: 'Dynamic Art',
    subtitle: 'Auto-tints from playing album cover',
  ),
  frostedGlass(
    id: 'frosted_glass',
    label: 'Frosted Glass',
    subtitle: 'Translucent blur-inspired glass card',
  ),
  midnightDark(
    id: 'midnight_dark',
    label: 'Midnight',
    subtitle: 'Deep charcoal studio surface',
  ),
  pureLight(
    id: 'pure_light',
    label: 'Light',
    subtitle: 'Crisp high-contrast light card',
  ),
  amoled(
    id: 'amoled',
    label: 'AMOLED',
    subtitle: 'True pitch black for OLED screens',
  );

  const HomeWidgetTheme({
    required this.id,
    required this.label,
    required this.subtitle,
  });

  final String id;
  final String label;
  final String subtitle;

  static HomeWidgetTheme fromId(String? raw) {
    for (final t in values) {
      if (t.id == raw) return t;
    }
    return HomeWidgetTheme.dynamicArt;
  }
}

/// Corner curvature options for home screen widgets.
enum HomeWidgetCornerStyle {
  sharp(id: 'sharp', label: 'Crisp', radiusDp: 12),
  rounded(id: 'rounded', label: 'Rounded', radiusDp: 22),
  pill(id: 'pill', label: 'Pill', radiusDp: 30);

  const HomeWidgetCornerStyle({
    required this.id,
    required this.label,
    required this.radiusDp,
  });

  final String id;
  final String label;
  final double radiusDp;

  static HomeWidgetCornerStyle fromId(String? raw) {
    for (final c in values) {
      if (c.id == raw) return c;
    }
    return HomeWidgetCornerStyle.rounded;
  }
}

/// Accent color presets for play button, progress bar, and active indicators.
enum HomeWidgetAccentPreset {
  auto(id: 'auto', label: 'Auto', color: null),
  sunsetCoral(id: 'sunset_coral', label: 'Coral', color: Color(0xFFFF6B4A)),
  mintWave(id: 'mint_wave', label: 'Mint', color: Color(0xFF2EE6A6)),
  berryPop(id: 'berry_pop', label: 'Berry', color: Color(0xFFF43F8E)),
  electricViolet(id: 'electric_violet', label: 'Violet', color: Color(0xFF8B5CF6)),
  matcha(id: 'matcha', label: 'Matcha', color: Color(0xFF84CC16)),
  pureWhite(id: 'pure_white', label: 'White', color: Color(0xFFFFFFFF));

  const HomeWidgetAccentPreset({
    required this.id,
    required this.label,
    required this.color,
  });

  final String id;
  final String label;
  final Color? color;

  static HomeWidgetAccentPreset fromId(String? raw) {
    for (final a in values) {
      if (a.id == raw) return a;
    }
    return HomeWidgetAccentPreset.auto;
  }
}

/// Typography style for home screen widgets (including Nothing-style dot-matrix & pixel fonts).
enum HomeWidgetFontStyle {
  modern(
    id: 'modern',
    label: 'Modern Sans',
    subtitle: 'Clean geometric system typography',
    fontFamily: null,
  ),
  nothingDots(
    id: 'nothing_dots',
    label: 'Nothing Dots',
    subtitle: 'Dot-matrix display inspired by Nothing OS',
    fontFamily: 'DotGothic16',
  ),
  retroPixel(
    id: 'retro_pixel',
    label: 'Retro Pixel',
    subtitle: 'Crisp 8-bit arcade pixel typography',
    fontFamily: 'Silkscreen',
  ),
  mono(
    id: 'mono',
    label: 'Tech Mono',
    subtitle: 'Precision studio monospace',
    fontFamily: 'monospace',
  );

  const HomeWidgetFontStyle({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.fontFamily,
  });

  final String id;
  final String label;
  final String subtitle;
  final String? fontFamily;

  static HomeWidgetFontStyle fromId(String? raw) {
    for (final f in values) {
      if (f.id == raw) return f;
    }
    return HomeWidgetFontStyle.modern;
  }
}

/// Progress bar visual style for home screen widgets.
enum HomeWidgetProgressStyle {
  wavy(
    id: 'wavy',
    label: 'Wavy',
    subtitle: 'Expressive Material squiggly wave',
  ),
  dotted(
    id: 'dotted',
    label: 'Nothing Dots',
    subtitle: 'Segmented dot-matrix progress',
  ),
  pill(
    id: 'pill',
    label: 'Classic Pill',
    subtitle: 'Smooth rounded progress bar',
  );

  const HomeWidgetProgressStyle({
    required this.id,
    required this.label,
    required this.subtitle,
  });

  final String id;
  final String label;
  final String subtitle;

  static HomeWidgetProgressStyle fromId(String? raw) {
    for (final p in values) {
      if (p.id == raw) return p;
    }
    return HomeWidgetProgressStyle.wavy;
  }
}

/// Persisted customization settings shared across all placed Songnest widgets.
@immutable
class HomeWidgetConfig {
  const HomeWidgetConfig({
    this.selectedStyle = HomeWidgetStyle.aurora,
    this.theme = HomeWidgetTheme.dynamicArt,
    this.cornerStyle = HomeWidgetCornerStyle.rounded,
    this.accentPreset = HomeWidgetAccentPreset.auto,
    this.fontStyle = HomeWidgetFontStyle.modern,
    this.progressStyle = HomeWidgetProgressStyle.wavy,
    this.opacity = 0.92,
    this.showArtwork = true,
    this.showArtist = true,
    this.showProgress = true,
    this.showLikeButton = true,
    this.showUpNext = true,
    this.showTimestamps = true,
  });

  final HomeWidgetStyle selectedStyle;
  final HomeWidgetTheme theme;
  final HomeWidgetCornerStyle cornerStyle;
  final HomeWidgetAccentPreset accentPreset;
  final HomeWidgetFontStyle fontStyle;
  final HomeWidgetProgressStyle progressStyle;
  final double opacity;
  final bool showArtwork;
  final bool showArtist;
  final bool showProgress;
  final bool showLikeButton;
  final bool showUpNext;
  final bool showTimestamps;

  static const HomeWidgetConfig defaults = HomeWidgetConfig();

  HomeWidgetConfig copyWith({
    HomeWidgetStyle? selectedStyle,
    HomeWidgetTheme? theme,
    HomeWidgetCornerStyle? cornerStyle,
    HomeWidgetAccentPreset? accentPreset,
    HomeWidgetFontStyle? fontStyle,
    HomeWidgetProgressStyle? progressStyle,
    double? opacity,
    bool? showArtwork,
    bool? showArtist,
    bool? showProgress,
    bool? showLikeButton,
    bool? showUpNext,
    bool? showTimestamps,
  }) {
    return HomeWidgetConfig(
      selectedStyle: selectedStyle ?? this.selectedStyle,
      theme: theme ?? this.theme,
      cornerStyle: cornerStyle ?? this.cornerStyle,
      accentPreset: accentPreset ?? this.accentPreset,
      fontStyle: fontStyle ?? this.fontStyle,
      progressStyle: progressStyle ?? this.progressStyle,
      opacity: (opacity ?? this.opacity).clamp(0.35, 1.0),
      showArtwork: showArtwork ?? this.showArtwork,
      showArtist: showArtist ?? this.showArtist,
      showProgress: showProgress ?? this.showProgress,
      showLikeButton: showLikeButton ?? this.showLikeButton,
      showUpNext: showUpNext ?? this.showUpNext,
      showTimestamps: showTimestamps ?? this.showTimestamps,
    );
  }

  Map<String, dynamic> toJson() => {
        'selectedStyle': selectedStyle.id,
        'theme': theme.id,
        'cornerStyle': cornerStyle.id,
        'cornerRadiusDp': cornerStyle.radiusDp,
        'accentPreset': accentPreset.id,
        'accentColorArgb': accentPreset.color?.toARGB32(),
        'fontStyle': fontStyle.id,
        'progressStyle': progressStyle.id,
        'opacity': opacity,
        'showArtwork': showArtwork,
        'showArtist': showArtist,
        'showProgress': showProgress,
        'showLikeButton': showLikeButton,
        'showUpNext': showUpNext,
        'showTimestamps': showTimestamps,
      };

  factory HomeWidgetConfig.fromJson(Map<String, dynamic> json) {
    final rawOpacity = json['opacity'];
    final parsedOpacity = rawOpacity is num ? rawOpacity.toDouble() : 0.92;
    return HomeWidgetConfig(
      selectedStyle: HomeWidgetStyle.fromId(json['selectedStyle'] as String?),
      theme: HomeWidgetTheme.fromId(json['theme'] as String?),
      cornerStyle: HomeWidgetCornerStyle.fromId(json['cornerStyle'] as String?),
      accentPreset:
          HomeWidgetAccentPreset.fromId(json['accentPreset'] as String?),
      fontStyle: HomeWidgetFontStyle.fromId(json['fontStyle'] as String?),
      progressStyle:
          HomeWidgetProgressStyle.fromId(json['progressStyle'] as String?),
      opacity: parsedOpacity.clamp(0.35, 1.0),
      showArtwork: json['showArtwork'] is bool ? json['showArtwork'] as bool : true,
      showArtist: json['showArtist'] is bool ? json['showArtist'] as bool : true,
      showProgress:
          json['showProgress'] is bool ? json['showProgress'] as bool : true,
      showLikeButton: json['showLikeButton'] is bool
          ? json['showLikeButton'] as bool
          : true,
      showUpNext:
          json['showUpNext'] is bool ? json['showUpNext'] as bool : true,
      showTimestamps: json['showTimestamps'] is bool
          ? json['showTimestamps'] as bool
          : true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HomeWidgetConfig &&
          selectedStyle == other.selectedStyle &&
          theme == other.theme &&
          cornerStyle == other.cornerStyle &&
          accentPreset == other.accentPreset &&
          fontStyle == other.fontStyle &&
          progressStyle == other.progressStyle &&
          (opacity - other.opacity).abs() < 0.001 &&
          showArtwork == other.showArtwork &&
          showArtist == other.showArtist &&
          showProgress == other.showProgress &&
          showLikeButton == other.showLikeButton &&
          showUpNext == other.showUpNext &&
          showTimestamps == other.showTimestamps;

  @override
  int get hashCode => Object.hash(
        selectedStyle,
        theme,
        cornerStyle,
        accentPreset,
        fontStyle,
        progressStyle,
        (opacity * 100).round(),
        showArtwork,
        showArtist,
        showProgress,
        showLikeButton,
        showUpNext,
        showTimestamps,
      );
}

/// Live playback state snapshot mirrored into Android AppWidgets.
@immutable
class HomeWidgetPlaybackSnapshot {
  const HomeWidgetPlaybackSnapshot({
    this.hasTrack = false,
    this.title = 'Songnest',
    this.artist = 'Tap to play music',
    this.album = '',
    this.coverUrl = '',
    this.upNextCovers = const [],
    this.playing = false,
    this.liked = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.primaryColorArgb = 0xFFFF6B4A,
    this.secondaryColorArgb = 0xFFFFB84D,
  });

  final bool hasTrack;
  final String title;
  final String artist;
  final String album;
  final String coverUrl;
  final List<String> upNextCovers;
  final bool playing;
  final bool liked;
  final int positionMs;
  final int durationMs;
  final int primaryColorArgb;
  final int secondaryColorArgb;

  double get progress =>
      durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;

  Map<String, dynamic> toJson() => {
        'hasTrack': hasTrack,
        'title': title,
        'artist': artist,
        'album': album,
        'coverUrl': coverUrl,
        'upNextCovers': upNextCovers,
        'playing': playing,
        'liked': liked,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'primaryColorArgb': primaryColorArgb,
        'secondaryColorArgb': secondaryColorArgb,
      };
}
