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

    final title = snapshot.hasTrack ? snapshot.title : 'Midnight City';
    final artist = snapshot.hasTrack ? snapshot.artist : 'M83 · Demo Preview';
    final progress = snapshot.hasTrack ? snapshot.progress : 0.42;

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
          playing: snapshot.playing,
          liked: snapshot.liked,
          progress: progress,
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
      HomeWidgetStyle.compact => SizedBox(width: 312, height: 68, child: content),
      HomeWidgetStyle.aurora => SizedBox(width: 312, height: 158, child: content),
      HomeWidgetStyle.vinyl => SizedBox(width: 174, height: 174, child: content),
      HomeWidgetStyle.glass => SizedBox(width: 312, height: 136, child: content),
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
                    style: TextStyle(fontSize: 11, color: artistColor),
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

class _AuroraPreviewBody extends StatelessWidget {
  const _AuroraPreviewBody({
    required this.config,
    required this.title,
    required this.artist,
    required this.coverUrl,
    required this.playing,
    required this.liked,
    required this.progress,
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
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              if (config.showArtwork) ...[
                _PreviewCover(
                  coverUrl: coverUrl,
                  size: 54,
                  radius: 14,
                  accent: accent,
                  secondary: secondary,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SONGNEST',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.6,
                        color: titleColor.withValues(alpha: 0.58),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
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
                        style: TextStyle(fontSize: 11.5, color: artistColor),
                      ),
                    ],
                  ],
                ),
              ),
              if (config.showLikeButton)
                _MiniIconBtn(
                  icon: LucideIcons.heart,
                  color: liked ? const Color(0xFFFF4D7D) : iconColor,
                  size: 18,
                  onTap: onToggleLike,
                ),
            ],
          ),
          if (config.showProgress) ...[
            const SizedBox(height: 12),
            _PreviewProgressBar(
              progress: progress,
              fillColor: accent,
              trackColor: isLight
                  ? Colors.black.withValues(alpha: 0.12)
                  : Colors.white.withValues(alpha: 0.2),
            ),
          ],
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _MiniIconBtn(
                icon: LucideIcons.skipBack,
                color: iconColor,
                size: 20,
                onTap: onPrev,
              ),
              const SizedBox(width: 20),
              _PlayCircleBtn(
                size: 44,
                playing: playing,
                accent: accent,
                iconColor: playIconColor,
                onTap: onPlayPause,
              ),
              const SizedBox(width: 20),
              _MiniIconBtn(
                icon: LucideIcons.skipForward,
                color: iconColor,
                size: 20,
                onTap: onNext,
              ),
            ],
          ),
        ],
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
              style: TextStyle(fontSize: 10.5, color: artistColor),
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
                              style: TextStyle(fontSize: 11.5, color: artistColor),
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
                  const SizedBox(height: 10),
                  _PreviewProgressBar(
                    progress: progress,
                    fillColor: accent,
                    trackColor: isLight
                        ? Colors.black.withValues(alpha: 0.12)
                        : Colors.white.withValues(alpha: 0.2),
                  ),
                ],
                const SizedBox(height: 10),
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
    required this.fillColor,
    required this.trackColor,
  });

  final double progress;
  final Color fillColor;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Container(
        height: 4.5,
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
}
