import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../shared/widgets/song_artwork.dart';
import 'widget_models.dart';

/// Live interactive Flutter preview of any of the 4 Songnest home screen
/// widgets, styled identically to the native Android RemoteViews renderer.
class HomeWidgetLivePreview extends StatelessWidget {
  const HomeWidgetLivePreview({
    super.key,
    required this.style,
    required this.config,
    required this.snapshot,
    this.onPlayPause,
    this.onNext,
    this.onPrev,
    this.onToggleLike,
  });

  final HomeWidgetStyle style;
  final HomeWidgetConfig config;
  final HomeWidgetPlaybackSnapshot snapshot;
  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onPrev;
  final VoidCallback? onToggleLike;

  @override
  Widget build(BuildContext context) {
    final effectiveTheme =
        style == HomeWidgetStyle.glass && config.theme == HomeWidgetTheme.dynamicArt
            ? HomeWidgetTheme.frostedGlass
            : config.theme;

    final isLight = effectiveTheme == HomeWidgetTheme.pureLight;
    final artPrimary = Color(snapshot.primaryColorArgb);
    final artSecondary = Color(snapshot.secondaryColorArgb);
    final accent = config.accentPreset.color ?? artPrimary;

    final titleColor = isLight ? const Color(0xFF1B1A20) : const Color(0xFFFFF7F2);
    final artistColor =
        isLight ? const Color(0xFF5F5D6B) : const Color(0xCCDED5E4);
    final iconColor = isLight ? const Color(0xFF1B1A20) : const Color(0xFFF4F3F0);
    final playIconColor =
        accent.computeLuminance() > 0.52 ? const Color(0xFF17161C) : Colors.white;

    final radius = BorderRadius.circular(config.cornerStyle.radiusDp);
    final decoration = _buildSurfaceDecoration(
      theme: effectiveTheme,
      opacity: config.opacity,
      radius: radius,
      primary: artPrimary,
      secondary: artSecondary,
    );

    final title = snapshot.hasTrack ? snapshot.title : 'Goon Gumpas';
    final artist = snapshot.hasTrack ? snapshot.artist : 'Aphex Twin · Demo';
    final progress = snapshot.hasTrack ? snapshot.progress : 0.42;
    final positionMs = snapshot.hasTrack ? snapshot.positionMs : 48000;
    final durationMs = snapshot.hasTrack ? snapshot.durationMs : 122000;

    Widget content = switch (style) {
      HomeWidgetStyle.compact => _CompactPreviewBody(
          config: config,
          title: title,
          artist: artist,
          coverUrl: snapshot.coverUrl,
          playing: snapshot.playing,
          titleColor: titleColor,
          artistColor: artistColor,
          iconColor: iconColor,
          accent: accent,
          secondary: artSecondary,
          playIconColor: playIconColor,
          onPlayPause: onPlayPause,
          onNext: onNext,
          onPrev: onPrev,
        ),
      HomeWidgetStyle.aurora => _AuroraPreviewBody(
          config: config,
          title: title,
          artist: artist,
          coverUrl: snapshot.coverUrl,
          upNextCovers: snapshot.upNextCovers,
          playing: snapshot.playing,
          liked: snapshot.liked,
          progress: progress,
          positionMs: positionMs,
          durationMs: durationMs,
          isLight: isLight,
          titleColor: titleColor,
          artistColor: artistColor,
          iconColor: iconColor,
          accent: accent,
          secondary: artSecondary,
          playIconColor: playIconColor,
          onPlayPause: onPlayPause,
          onNext: onNext,
          onPrev: onPrev,
          onToggleLike: onToggleLike,
        ),
      HomeWidgetStyle.vinyl => _VinylPreviewBody(
          config: config,
          title: title,
          artist: artist,
          coverUrl: snapshot.coverUrl,
          playing: snapshot.playing,
          liked: snapshot.liked,
          titleColor: titleColor,
          artistColor: artistColor,
          iconColor: iconColor,
          accent: accent,
          playIconColor: playIconColor,
          onPlayPause: onPlayPause,
          onNext: onNext,
          onPrev: onPrev,
          onToggleLike: onToggleLike,
        ),
      HomeWidgetStyle.glass => _GlassPreviewBody(
          config: config,
          title: title,
          artist: artist,
          coverUrl: snapshot.coverUrl,
          playing: snapshot.playing,
          liked: snapshot.liked,
          progress: progress,
          positionMs: positionMs,
          durationMs: durationMs,
          isLight: isLight,
          titleColor: titleColor,
          artistColor: artistColor,
          iconColor: iconColor,
          accent: accent,
          secondary: artSecondary,
          playIconColor: playIconColor,
          onPlayPause: onPlayPause,
          onNext: onNext,
          onPrev: onPrev,
          onToggleLike: onToggleLike,
        ),
    };

    final sized = switch (style) {
      HomeWidgetStyle.compact => SizedBox(width: 318, height: 70, child: content),
      HomeWidgetStyle.aurora => SizedBox(width: 326, height: 162, child: content),
      HomeWidgetStyle.vinyl => SizedBox(width: 176, height: 176, child: content),
      HomeWidgetStyle.glass => SizedBox(width: 320, height: 144, child: content),
    };

    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: effectiveTheme == HomeWidgetTheme.frostedGlass ? 16 : 0,
          sigmaY: effectiveTheme == HomeWidgetTheme.frostedGlass ? 16 : 0,
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          decoration: decoration,
          child: sized,
        ),
      ),
    );
  }

  BoxDecoration _buildSurfaceDecoration({
    required HomeWidgetTheme theme,
    required double opacity,
    required BorderRadius radius,
    required Color primary,
    required Color secondary,
  }) {
    final a = opacity.clamp(0.35, 1.0);
    return switch (theme) {
      HomeWidgetTheme.pureLight => BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFFFDFBF9).withValues(alpha: a),
              const Color(0xFFF2EFEA).withValues(alpha: a),
            ],
          ),
          border: Border.all(color: Colors.black.withValues(alpha: 0.1)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
      HomeWidgetTheme.amoled => BoxDecoration(
          borderRadius: radius,
          color: Colors.black.withValues(alpha: a),
          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
        ),
      HomeWidgetTheme.midnightDark => BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFF1E1B28).withValues(alpha: a),
              const Color(0xFF100E16).withValues(alpha: a),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
      HomeWidgetTheme.frostedGlass => BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(const Color(0xFF1B1926), primary, 0.22)!
                  .withValues(alpha: (a * 0.78).clamp(0.28, 0.92)),
              Color.lerp(const Color(0xFF111019), secondary, 0.16)!
                  .withValues(alpha: (a * 0.78).clamp(0.28, 0.92)),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
        ),
      HomeWidgetTheme.dynamicArt => BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(const Color(0xFF140F1C), primary, 0.44)!
                  .withValues(alpha: a),
              Color.lerp(const Color(0xFF0D0A12), secondary, 0.28)!
                  .withValues(alpha: a),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
    };
  }
}

class _CompactPreviewBody extends StatelessWidget {
  const _CompactPreviewBody({
    required this.config,
    required this.title,
    required this.artist,
    required this.coverUrl,
    required this.playing,
    required this.titleColor,
    required this.artistColor,
    required this.iconColor,
    required this.accent,
    required this.secondary,
    required this.playIconColor,
    this.onPlayPause,
    this.onNext,
    this.onPrev,
  });

  final HomeWidgetConfig config;
  final String title;
  final String artist;
  final String coverUrl;
  final bool playing;
  final Color titleColor;
  final Color artistColor;
  final Color iconColor;
  final Color accent;
  final Color secondary;
  final Color playIconColor;
  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onPrev;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      child: Row(
        children: [
          if (config.showArtwork) ...[
            _PreviewCover(
              coverUrl: coverUrl,
              size: 46,
              radius: 12,
              accent: accent,
              secondary: secondary,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: config.fontStyle.fontFamily,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                if (config.showArtist) ...[
                  const SizedBox(height: 2),
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: config.fontStyle.fontFamily,
                      fontSize: 11,
                      color: artistColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
          _MiniIconBtn(
            icon: LucideIcons.skipBack,
            color: iconColor,
            size: 16,
            onTap: onPrev,
          ),
          const SizedBox(width: 4),
          _PlayCircleBtn(
            size: 36,
            playing: playing,
            accent: accent,
            iconColor: playIconColor,
            onTap: onPlayPause,
          ),
          const SizedBox(width: 4),
          _MiniIconBtn(
            icon: LucideIcons.skipForward,
            color: iconColor,
            size: 16,
            onTap: onNext,
          ),
        ],
      ),
    );
  }
}

String _formatDurationMs(int ms) {
  final totalSec = (ms / 1000).floor().clamp(0, 359999);
  final min = totalSec ~/ 60;
  final sec = totalSec % 60;
  return '$min:${sec.toString().padLeft(2, '0')}';
}

class _AuroraPreviewBody extends StatelessWidget {
  const _AuroraPreviewBody({
    required this.config,
    required this.title,
    required this.artist,
    required this.coverUrl,
    required this.upNextCovers,
    required this.playing,
    required this.liked,
    required this.progress,
    required this.positionMs,
    required this.durationMs,
    required this.isLight,
    required this.titleColor,
    required this.artistColor,
    required this.iconColor,
    required this.accent,
    required this.secondary,
    required this.playIconColor,
    this.onPlayPause,
    this.onNext,
    this.onPrev,
    this.onToggleLike,
  });

  final HomeWidgetConfig config;
  final String title;
  final String artist;
  final String coverUrl;
  final List<String> upNextCovers;
  final bool playing;
  final bool liked;
  final double progress;
  final int positionMs;
  final int durationMs;
  final bool isLight;
  final Color titleColor;
  final Color artistColor;
  final Color iconColor;
  final Color accent;
  final Color secondary;
  final Color playIconColor;
  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onPrev;
  final VoidCallback? onToggleLike;

  @override
  Widget build(BuildContext context) {
    final innerBg = isLight
        ? Colors.black.withValues(alpha: 0.05)
        : Colors.white.withValues(alpha: 0.06);
    final innerBorder = isLight
        ? Colors.black.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.12);
    final tileBg = isLight
        ? Colors.black.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.08);
    final tileBorder = isLight
        ? Colors.black.withValues(alpha: 0.09)
        : Colors.white.withValues(alpha: 0.11);
    final fontFamily = config.fontStyle.fontFamily;
    final innerRadius = math.max(10.0, config.cornerStyle.radiusDp - 6);

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          // Left main deck card: artwork + up-next strip + metadata + wavy progress
          Expanded(
            flex: 19,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: innerBg,
                borderRadius: BorderRadius.circular(innerRadius),
                border: Border.all(color: innerBorder, width: 0.9),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accent.withValues(alpha: isLight ? 0.12 : 0.24),
                    secondary.withValues(alpha: isLight ? 0.05 : 0.10),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top row: main cover + faded up-next queue covers
                  if (config.showArtwork)
                    Row(
                      children: [
                        _PreviewCover(
                          coverUrl: coverUrl,
                          size: 46,
                          radius: 10,
                          accent: accent,
                          secondary: secondary,
                        ),
                        if (config.showUpNext) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            child: Row(
                              children: List.generate(3, (idx) {
                                final nextUrl = idx < upNextCovers.length
                                    ? upNextCovers[idx]
                                    : '';
                                final fade = 0.56 - (idx * 0.14);
                                return Padding(
                                  padding: const EdgeInsets.only(right: 5),
                                  child: Opacity(
                                    opacity: fade.clamp(0.22, 0.7),
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        _PreviewCover(
                                          coverUrl: nextUrl,
                                          size: 34,
                                          radius: 8,
                                          accent: idx.isEven ? secondary : accent,
                                          secondary: accent,
                                        ),
                                        Container(
                                          width: 16,
                                          height: 16,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.black.withValues(alpha: 0.45),
                                          ),
                                          child: const Icon(
                                            LucideIcons.play,
                                            size: 8,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                        ],
                      ],
                    ),
                  const Spacer(),
                  // Artist & Title + Audio/Output pill
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (config.showArtist)
                              Text(
                                artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: fontFamily,
                                  fontSize: 10.5,
                                  color: artistColor,
                                ),
                              ),
                            const SizedBox(height: 1),
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: fontFamily,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: titleColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tileBg,
                          border: Border.all(color: tileBorder, width: 0.8),
                        ),
                        child: Icon(
                          playing ? LucideIcons.audioLines : LucideIcons.headphones,
                          size: 12,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                  if (config.showProgress) ...[
                    const SizedBox(height: 7),
                    _PreviewProgressBar(
                      progress: progress,
                      style: config.progressStyle,
                      fillColor: accent,
                      trackColor: isLight
                          ? Colors.black.withValues(alpha: 0.14)
                          : Colors.white.withValues(alpha: 0.22),
                    ),
                    if (config.showTimestamps) ...[
                      const SizedBox(height: 3),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDurationMs(positionMs),
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontSize: 9.5,
                              color: artistColor,
                            ),
                          ),
                          Text(
                            _formatDurationMs(durationMs),
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontSize: 9.5,
                              color: artistColor,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Right 2x2 Bento tactile button grid
          Expanded(
            flex: 10,
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: _BentoControlTile(
                          icon: config.showLikeButton
                              ? (liked ? LucideIcons.heart : LucideIcons.plus)
                              : LucideIcons.sparkles,
                          iconColor: config.showLikeButton && liked
                              ? const Color(0xFFFF4D7D)
                              : iconColor,
                          bgColor: tileBg,
                          borderColor: tileBorder,
                          radius: innerRadius * 0.82,
                          onTap: config.showLikeButton ? onToggleLike : null,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _BentoControlTile(
                          icon: playing ? LucideIcons.pause : LucideIcons.play,
                          iconColor: playIconColor,
                          bgColor: accent,
                          borderColor: accent.withValues(alpha: 0.6),
                          radius: innerRadius * 0.82,
                          onTap: onPlayPause,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: _BentoControlTile(
                          icon: LucideIcons.skipBack,
                          iconColor: iconColor,
                          bgColor: tileBg,
                          borderColor: tileBorder,
                          radius: innerRadius * 0.82,
                          onTap: onPrev,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _BentoControlTile(
                          icon: LucideIcons.skipForward,
                          iconColor: iconColor,
                          bgColor: tileBg,
                          borderColor: tileBorder,
                          radius: innerRadius * 0.82,
                          onTap: onNext,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BentoControlTile extends StatelessWidget {
  const _BentoControlTile({
    required this.icon,
    required this.iconColor,
    required this.bgColor,
    required this.borderColor,
    required this.radius,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color bgColor;
  final Color borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor, width: 0.9),
        ),
        child: Center(
          child: Icon(icon, size: 18, color: iconColor),
        ),
      ),
    );
  }
}

class _VinylPreviewBody extends StatelessWidget {
  const _VinylPreviewBody({
    required this.config,
    required this.title,
    required this.artist,
    required this.coverUrl,
    required this.playing,
    required this.liked,
    required this.titleColor,
    required this.artistColor,
    required this.iconColor,
    required this.accent,
    required this.playIconColor,
    this.onPlayPause,
    this.onNext,
    this.onPrev,
    this.onToggleLike,
  });

  final HomeWidgetConfig config;
  final String title;
  final String artist;
  final String coverUrl;
  final bool playing;
  final bool liked;
  final Color titleColor;
  final Color artistColor;
  final Color iconColor;
  final Color accent;
  final Color playIconColor;
  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onPrev;
  final VoidCallback? onToggleLike;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          if (config.showArtwork)
            SizedBox(
              width: 82,
              height: 82,
              child: Stack(
                children: [
                  Center(
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [Color(0xFF24222A), Color(0xFF0C0B10)],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                          width: 1.2,
                        ),
                      ),
                      child: Center(
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            ClipOval(
                              child: coverUrl.isNotEmpty
                                  ? SongArtwork(
                                      url: coverUrl,
                                      width: 48,
                                      height: 48,
                                      borderRadius: 24,
                                    )
                                  : Container(
                                      width: 48,
                                      height: 48,
                                      color: accent,
                                    ),
                            ),
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF141219),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.4),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: _PlayCircleBtn(
                      size: 32,
                      playing: playing,
                      accent: accent,
                      iconColor: playIconColor,
                      onTap: onPlayPause,
                    ),
                  ),
                ],
              ),
            )
          else
            _PlayCircleBtn(
              size: 42,
              playing: playing,
              accent: accent,
              iconColor: playIconColor,
              onTap: onPlayPause,
            ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: config.fontStyle.fontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: titleColor,
            ),
          ),
          if (config.showArtist)
            Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: config.fontStyle.fontFamily,
                fontSize: 10.5,
                color: artistColor,
              ),
            ),
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _MiniIconBtn(
                icon: LucideIcons.skipBack,
                color: iconColor,
                size: 15,
                onTap: onPrev,
              ),
              if (config.showLikeButton) ...[
                const SizedBox(width: 14),
                _MiniIconBtn(
                  icon: LucideIcons.heart,
                  color: liked ? const Color(0xFFFF4D7D) : iconColor,
                  size: 15,
                  onTap: onToggleLike,
                ),
              ],
              const SizedBox(width: 14),
              _MiniIconBtn(
                icon: LucideIcons.skipForward,
                color: iconColor,
                size: 15,
                onTap: onNext,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GlassPreviewBody extends StatelessWidget {
  const _GlassPreviewBody({
    required this.config,
    required this.title,
    required this.artist,
    required this.coverUrl,
    required this.playing,
    required this.liked,
    required this.progress,
    required this.positionMs,
    required this.durationMs,
    required this.isLight,
    required this.titleColor,
    required this.artistColor,
    required this.iconColor,
    required this.accent,
    required this.secondary,
    required this.playIconColor,
    this.onPlayPause,
    this.onNext,
    this.onPrev,
    this.onToggleLike,
  });

  final HomeWidgetConfig config;
  final String title;
  final String artist;
  final String coverUrl;
  final bool playing;
  final bool liked;
  final double progress;
  final int positionMs;
  final int durationMs;
  final bool isLight;
  final Color titleColor;
  final Color artistColor;
  final Color iconColor;
  final Color accent;
  final Color secondary;
  final Color playIconColor;
  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onPrev;
  final VoidCallback? onToggleLike;

  @override
  Widget build(BuildContext context) {
    final fontFamily = config.fontStyle.fontFamily;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          if (config.showArtwork) ...[
            _PreviewCover(
              coverUrl: coverUrl,
              size: 88,
              radius: 16,
              accent: accent,
              secondary: secondary,
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                          if (config.showArtist) ...[
                            const SizedBox(height: 2),
                            Text(
                              artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: fontFamily,
                                fontSize: 11.5,
                                color: artistColor,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (config.showLikeButton)
                      _MiniIconBtn(
                        icon: LucideIcons.heart,
                        color: liked ? const Color(0xFFFF4D7D) : iconColor,
                        size: 16,
                        onTap: onToggleLike,
                      ),
                  ],
                ),
                if (config.showProgress) ...[
                  const SizedBox(height: 9),
                  _PreviewProgressBar(
                    progress: progress,
                    style: config.progressStyle,
                    fillColor: accent,
                    trackColor: isLight
                        ? Colors.black.withValues(alpha: 0.12)
                        : Colors.white.withValues(alpha: 0.2),
                  ),
                  if (config.showTimestamps) ...[
                    const SizedBox(height: 3),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatDurationMs(positionMs),
                          style: TextStyle(
                            fontFamily: fontFamily,
                            fontSize: 9.5,
                            color: artistColor,
                          ),
                        ),
                        Text(
                          _formatDurationMs(durationMs),
                          style: TextStyle(
                            fontFamily: fontFamily,
                            fontSize: 9.5,
                            color: artistColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    _MiniIconBtn(
                      icon: LucideIcons.skipBack,
                      color: iconColor,
                      size: 17,
                      onTap: onPrev,
                    ),
                    const SizedBox(width: 14),
                    _PlayCircleBtn(
                      size: 38,
                      playing: playing,
                      accent: accent,
                      iconColor: playIconColor,
                      onTap: onPlayPause,
                    ),
                    const SizedBox(width: 14),
                    _MiniIconBtn(
                      icon: LucideIcons.skipForward,
                      color: iconColor,
                      size: 17,
                      onTap: onNext,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewCover extends StatelessWidget {
  const _PreviewCover({
    required this.coverUrl,
    required this.size,
    required this.radius,
    required this.accent,
    required this.secondary,
  });

  final String coverUrl;
  final double size;
  final double radius;
  final Color accent;
  final Color secondary;

  @override
  Widget build(BuildContext context) {
    if (coverUrl.isNotEmpty) {
      return SongArtwork(
        url: coverUrl,
        width: size,
        height: size,
        borderRadius: radius,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent, secondary],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Icon(
        LucideIcons.music,
        size: size * 0.44,
        color: Colors.white.withValues(alpha: 0.92),
      ),
    );
  }
}

class _PlayCircleBtn extends StatelessWidget {
  const _PlayCircleBtn({
    required this.size,
    required this.playing,
    required this.accent,
    required this.iconColor,
    this.onTap,
  });

  final double size;
  final bool playing;
  final Color accent;
  final Color iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: accent,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.35),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Icon(
          playing ? LucideIcons.pause : LucideIcons.play,
          size: size * 0.46,
          color: iconColor,
        ),
      ),
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  const _MiniIconBtn({
    required this.icon,
    required this.color,
    required this.size,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(icon, size: size, color: color),
      ),
    );
  }
}

class _PreviewProgressBar extends StatelessWidget {
  const _PreviewProgressBar({
    required this.progress,
    required this.style,
    required this.fillColor,
    required this.trackColor,
  });

  final double progress;
  final HomeWidgetProgressStyle style;
  final Color fillColor;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    if (style == HomeWidgetProgressStyle.pill) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: Container(
          height: 5,
          color: trackColor,
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: progress.clamp(0.05, 1.0),
            child: Container(
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 12,
      width: double.infinity,
      child: CustomPaint(
        painter: _WidgetProgressPainter(
          progress: progress.clamp(0.04, 1.0),
          style: style,
          fillColor: fillColor,
          trackColor: trackColor,
        ),
      ),
    );
  }
}

class _WidgetProgressPainter extends CustomPainter {
  const _WidgetProgressPainter({
    required this.progress,
    required this.style,
    required this.fillColor,
    required this.trackColor,
  });

  final double progress;
  final HomeWidgetProgressStyle style;
  final Color fillColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final splitX = (size.width * progress).clamp(6.0, size.width - 4.0);

    if (style == HomeWidgetProgressStyle.dotted) {
      const dotRadius = 2.1;
      const step = 7.5;
      final activePaint = Paint()..color = fillColor;
      final inactivePaint = Paint()..color = trackColor;
      for (double x = dotRadius; x <= size.width - dotRadius; x += step) {
        final isActive = x <= splitX;
        canvas.drawCircle(
          Offset(x, cy),
          isActive ? dotRadius * 1.15 : dotRadius * 0.85,
          isActive ? activePaint : inactivePaint,
        );
      }
      return;
    }

    // Wavy Material Expressive squiggly progress bar
    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(splitX, cy), Offset(size.width, cy), trackPaint);

    final wavePath = Path();
    const amplitude = 2.7;
    const wavelength = 13.0;
    for (double x = 0; x <= splitX; x += 1.5) {
      final y = cy + math.sin((x / wavelength) * 2 * math.pi) * amplitude;
      if (x == 0) {
        wavePath.moveTo(x, y);
      } else {
        wavePath.lineTo(x, y);
      }
    }

    final wavePaint = Paint()
      ..color = fillColor
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(wavePath, wavePaint);

    // Glowing thumb pill/dot at the progress tip
    final tipY = cy + math.sin((splitX / wavelength) * 2 * math.pi) * amplitude;
    canvas.drawCircle(
      Offset(splitX, tipY),
      3.8,
      Paint()..color = fillColor,
    );
  }

  @override
  bool shouldRepaint(covariant _WidgetProgressPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.style != style ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.trackColor != trackColor;
}
