import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/native/android_widget_channel.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/playful_motion.dart';
import '../library/music_data_controller.dart';
import '../player/player_controller.dart';
import 'home_widget_controller.dart';
import 'widget_models.dart';
import 'widget_preview_cards.dart';

enum _PreviewWallpaper {
  nebula('Nebula', [Color(0xFF1A103D), Color(0xFF3E1C59), Color(0xFF0E1B3A)]),
  sunset('Sunset', [Color(0xFF4A1942), Color(0xFFB83B5E), Color(0xFFF08A5D)]),
  daylight('Daylight', [Color(0xFFDCEEFB), Color(0xFFE9D8FD), Color(0xFFFCE7F3)]);

  const _PreviewWallpaper(this.label, this.colors);
  final String label;
  final List<Color> colors;
}

/// Interactive studio for previewing, customizing, and pinning Songnest's
/// 4 Android home screen widgets.
class WidgetStudioScreen extends ConsumerStatefulWidget {
  const WidgetStudioScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
  });

  final double topInset;
  final double bottomInset;

  @override
  ConsumerState<WidgetStudioScreen> createState() => _WidgetStudioScreenState();
}

class _WidgetStudioScreenState extends ConsumerState<WidgetStudioScreen> {
  _PreviewWallpaper _wallpaper = _PreviewWallpaper.nebula;
  Map<String, int> _placedCounts = const {'total': 0};
  bool _pinning = false;
  bool _demoPlaying = true;
  bool _demoLiked = true;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refreshPlacedCounts();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshPlacedCounts() async {
    final counts =
        await ref.read(androidWidgetChannelProvider).getPlacedWidgetCounts();
    if (mounted) setState(() => _placedCounts = counts);
  }

  Future<void> _pinSelectedWidget(HomeWidgetStyle style) async {
    if (_pinning) return;
    setState(() => _pinning = true);
    try {
      // Ensure latest config is persisted to native before pinning.
      ref.read(homeWidgetSyncProvider).syncNow();
      final result =
          await ref.read(androidWidgetChannelProvider).requestPinWidget(style);
      if (!mounted) return;
      switch (result) {
        case PinWidgetResult.requested:
          ref.read(toastProvider.notifier).show(
                'Confirm on your home screen to place ${style.label}',
              );
          _refreshTimer?.cancel();
          _refreshTimer = Timer(
            const Duration(seconds: 2),
            () => unawaited(_refreshPlacedCounts()),
          );
        case PinWidgetResult.unsupported:
          ref.read(toastProvider.notifier).show(
                'Long-press your home screen → Widgets → Songnest',
              );
        case PinWidgetResult.failed:
          ref.read(toastProvider.notifier).show(
                'Couldn\'t pin automatically — add from your home screen widget picker',
              );
      }
    } finally {
      if (mounted) setState(() => _pinning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final config = ref.watch(homeWidgetConfigProvider);
    final configCtrl = ref.read(homeWidgetConfigProvider.notifier);
    final player = ref.watch(playerProvider);
    final time = ref.watch(playbackTimeProvider);
    final musicData = ref.watch(musicDataProvider);
    final artPalette = ref.watch(activeArtworkPaletteProvider);
    final appPalette = ref.watch(themePaletteProvider);

    final liveSnapshot = buildWidgetPlaybackSnapshot(
      player: player,
      time: time,
      musicData: musicData,
      artPalette: artPalette,
      appPalette: appPalette,
    );

    final previewSnapshot = liveSnapshot.hasTrack
        ? liveSnapshot
        : HomeWidgetPlaybackSnapshot(
            hasTrack: false,
            title: 'Midnight City',
            artist: 'M83 · Demo Preview',
            playing: _demoPlaying,
            liked: _demoLiked,
            positionMs: 92000,
            durationMs: 243000,
            primaryColorArgb: liveSnapshot.primaryColorArgb,
            secondaryColorArgb: liveSnapshot.secondaryColorArgb,
          );

    final totalPlaced = _placedCounts['total'] ?? 0;
    final selectedStyle = config.selectedStyle;

    return ListView(
      padding: EdgeInsets.fromLTRB(20, widget.topInset, 20, widget.bottomInset),
      children: [
        // Live Home Screen Wallpaper Stage
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: _wallpaper.colors,
            ),
            border: Border.all(color: c.border.withValues(alpha: 0.4)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              children: [
                // Fake phone status bar + wallpaper switcher
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${selectedStyle.label} · ${selectedStyle.sizeLabel}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        for (final wp in _PreviewWallpaper.values)
                          GestureDetector(
                            onTap: () => setState(() => _wallpaper = wp),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              margin: const EdgeInsets.only(left: 6),
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(colors: wp.colors),
                                border: Border.all(
                                  color: _wallpaper == wp
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.35),
                                  width: _wallpaper == wp ? 2.2 : 1,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Center(
                    key: ValueKey(selectedStyle),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: HomeWidgetLivePreview(
                        style: selectedStyle,
                        config: config,
                        snapshot: previewSnapshot,
                        onPlayPause: () {
                          if (liveSnapshot.hasTrack) {
                            ref.read(playerProvider.notifier).toggle();
                          } else {
                            setState(() => _demoPlaying = !_demoPlaying);
                          }
                        },
                        onNext: () {
                          if (liveSnapshot.hasTrack) {
                            ref.read(playerProvider.notifier).next(manual: true);
                          }
                        },
                        onPrev: () {
                          if (liveSnapshot.hasTrack) {
                            ref.read(playerProvider.notifier).prev();
                          }
                        },
                        onToggleLike: () {
                          final track = player.currentTrack;
                          if (track != null) {
                            unawaited(
                              ref
                                  .read(musicDataProvider.notifier)
                                  .toggleLike(track),
                            );
                          } else {
                            setState(() => _demoLiked = !_demoLiked);
                          }
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  selectedStyle.subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: _wallpaper == _PreviewWallpaper.daylight
                        ? const Color(0xFF332E3C)
                        : Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Primary CTA: Add to Home Screen
        BouncyTap(
          haptic: true,
          onTap: _pinning ? null : () => _pinSelectedWidget(selectedStyle),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
            decoration: BoxDecoration(
              color: c.primary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  LucideIcons.plus,
                  size: 18,
                  color: c.primaryForeground,
                ),
                const SizedBox(width: 8),
                Text(
                  _pinning
                      ? 'Opening home screen…'
                      : 'Add ${selectedStyle.label} to Home Screen',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: c.primaryForeground,
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              LucideIcons.smartphone,
              size: 13,
              color: c.mutedForeground,
            ),
            const SizedBox(width: 6),
            Text(
              totalPlaced > 0
                  ? '$totalPlaced Songnest widget${totalPlaced == 1 ? '' : 's'} active on your home screen'
                  : 'All 4 styles are also available in Android\'s widget picker',
              style: TextStyle(fontSize: 12, color: c.mutedForeground),
            ),
          ],
        ),

        const SizedBox(height: 22),

        // Section 1: 4 Widget Styles
        _SectionLabel(icon: LucideIcons.layoutGrid, label: 'WIDGET STYLE (4)'),
        const SizedBox(height: 10),
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: HomeWidgetStyle.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final s = HomeWidgetStyle.values[index];
              final selected = selectedStyle == s;
              final placed = _placedCounts[s.id] ?? 0;
              return BouncyTap(
                haptic: true,
                onTap: () => configCtrl.setSelectedStyle(s),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 138,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: selected
                        ? c.primary.withValues(alpha: 0.14)
                        : c.subtleFill,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selected
                          ? c.primary
                          : c.border.withValues(alpha: 0.45),
                      width: selected ? 1.8 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Icon(
                            _iconForStyle(s),
                            size: 18,
                            color: selected ? c.primary : c.mutedForeground,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? c.primary.withValues(alpha: 0.2)
                                  : c.card.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              placed > 0 ? '${s.sizeLabel} · $placed' : s.sizeLabel,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: selected ? c.primary : c.mutedForeground,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        s.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected ? c.foreground : c.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 22),

        // Section 2: Surface Theme
        _SectionLabel(icon: LucideIcons.sparkles, label: 'SURFACE THEME'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in HomeWidgetTheme.values)
              BouncyTap(
                haptic: true,
                onTap: () => configCtrl.setTheme(t),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: config.theme == t
                        ? c.primary.withValues(alpha: 0.16)
                        : c.subtleFill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: config.theme == t
                          ? c.primary
                          : c.border.withValues(alpha: 0.45),
                      width: config.theme == t ? 1.6 : 1,
                    ),
                  ),
                  child: Text(
                    t.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: config.theme == t
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: config.theme == t
                          ? c.foreground
                          : c.mutedForeground,
                    ),
                  ),
                ),
              ),
          ],
        ),

        const SizedBox(height: 22),

        // Section 3: Accent Color
        _SectionLabel(icon: LucideIcons.palette, label: 'ACCENT COLOR'),
        const SizedBox(height: 10),
        SizedBox(
          height: 62,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: HomeWidgetAccentPreset.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, idx) {
              final preset = HomeWidgetAccentPreset.values[idx];
              final selected = config.accentPreset == preset;
              return BouncyTap(
                haptic: true,
                onTap: () => configCtrl.setAccentPreset(preset),
                child: Column(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: preset.color,
                        gradient: preset.color == null
                            ? LinearGradient(
                                colors: [
                                  Color(previewSnapshot.primaryColorArgb),
                                  Color(previewSnapshot.secondaryColorArgb),
                                ],
                              )
                            : null,
                        border: Border.all(
                          color: selected
                              ? c.foreground
                              : c.border.withValues(alpha: 0.6),
                          width: selected ? 2.4 : 1,
                        ),
                      ),
                      child: selected
                          ? Icon(
                              LucideIcons.check,
                              size: 16,
                              color: (preset.color ??
                                              Color(
                                                previewSnapshot
                                                    .primaryColorArgb,
                                              ))
                                          .computeLuminance() >
                                      0.55
                                  ? Colors.black
                                  : Colors.white,
                            )
                          : null,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      preset.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? c.foreground : c.mutedForeground,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 22),

        // Section 3b: Widget Typography (Nothing Dots / Retro Pixel / Tech Mono / Modern)
        _SectionLabel(icon: LucideIcons.type, label: 'WIDGET FONT'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in HomeWidgetFontStyle.values)
              BouncyTap(
                haptic: true,
                onTap: () => configCtrl.setFontStyle(f),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: config.fontStyle == f
                        ? c.primary.withValues(alpha: 0.16)
                        : c.subtleFill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: config.fontStyle == f
                          ? c.primary
                          : c.border.withValues(alpha: 0.45),
                      width: config.fontStyle == f ? 1.6 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        f.label,
                        style: TextStyle(
                          fontFamily: f.fontFamily,
                          fontSize: 13,
                          fontWeight: config.fontStyle == f
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: config.fontStyle == f
                              ? c.foreground
                              : c.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),

        const SizedBox(height: 22),

        // Section 3c: Progress Bar Style (Wavy / Nothing Dots / Classic Pill)
        _SectionLabel(icon: LucideIcons.audioWaveform, label: 'PROGRESS BAR STYLE'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: c.subtleFill,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              for (final p in HomeWidgetProgressStyle.values)
                Expanded(
                  child: GestureDetector(
                    onTap: () => configCtrl.setProgressStyle(p),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: config.progressStyle == p
                            ? c.primary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        p.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: config.progressStyle == p
                              ? c.primaryForeground
                              : c.mutedForeground,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 22),

        // Section 4: Corner Roundness & Opacity
        _SectionLabel(icon: LucideIcons.slidersHorizontal, label: 'SHAPE & TRANSPARENCY'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.subtleFill,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Background opacity',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.foreground,
                    ),
                  ),
                  Text(
                    '${(config.opacity * 100).round()}%',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                value: config.opacity,
                min: 0.35,
                max: 1.0,
                divisions: 13,
                activeColor: c.primary,
                onChanged: (v) => configCtrl.setOpacity(v),
              ),
              const SizedBox(height: 6),
              Text(
                'Corner roundness',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: c.foreground,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: c.card.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    for (final corner in HomeWidgetCornerStyle.values)
                      Expanded(
                        child: GestureDetector(
                          onTap: () => configCtrl.setCornerStyle(corner),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: config.cornerStyle == corner
                                  ? c.primary
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              corner.label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: config.cornerStyle == corner
                                    ? c.primaryForeground
                                    : c.mutedForeground,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 22),

        // Section 5: Elements visibility
        _SectionLabel(icon: LucideIcons.eye, label: 'WIDGET ELEMENTS'),
        const SizedBox(height: 10),
        _WidgetToggleTile(
          icon: LucideIcons.image,
          title: 'Show album artwork',
          subtitle: 'Display cover art or vinyl disc on the widget',
          value: config.showArtwork,
          onChanged: configCtrl.setShowArtwork,
        ),
        const SizedBox(height: 8),
        _WidgetToggleTile(
          icon: LucideIcons.user,
          title: 'Show artist name',
          subtitle: 'Show artist line beneath the track title',
          value: config.showArtist,
          onChanged: configCtrl.setShowArtist,
        ),
        const SizedBox(height: 8),
        _WidgetToggleTile(
          icon: LucideIcons.activity,
          title: 'Show progress bar',
          subtitle: 'Track playback progress on Bento Deck & Glass widgets',
          value: config.showProgress,
          onChanged: configCtrl.setShowProgress,
        ),
        const SizedBox(height: 8),
        _WidgetToggleTile(
          icon: LucideIcons.clock,
          title: 'Show timestamps',
          subtitle: 'Display elapsed & total song time under progress bar',
          value: config.showTimestamps,
          onChanged: configCtrl.setShowTimestamps,
        ),
        const SizedBox(height: 8),
        _WidgetToggleTile(
          icon: LucideIcons.listMusic,
          title: 'Show up-next queue covers',
          subtitle: 'Preview upcoming album covers in Bento Deck',
          value: config.showUpNext,
          onChanged: configCtrl.setShowUpNext,
        ),
        const SizedBox(height: 8),
        _WidgetToggleTile(
          icon: LucideIcons.heart,
          title: 'Show favorite button',
          subtitle: 'Like or unlike tracks right from your home screen',
          value: config.showLikeButton,
          onChanged: configCtrl.setShowLikeButton,
        ),

        const SizedBox(height: 18),

        // Reset button
        Center(
          child: OutlinedButton.icon(
            onPressed: () {
              unawaited(configCtrl.resetDefaults());
              ref.read(toastProvider.notifier).show('Widget style reset to defaults');
            },
            icon: Icon(LucideIcons.rotateCcw, size: 15, color: c.mutedForeground),
            label: Text(
              'Reset widget customization',
              style: TextStyle(fontSize: 13, color: c.mutedForeground),
            ),
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              side: BorderSide(color: c.border.withValues(alpha: 0.6)),
            ),
          ),
        ),
      ],
    );
  }

  IconData _iconForStyle(HomeWidgetStyle style) => switch (style) {
        HomeWidgetStyle.compact => LucideIcons.minus,
        HomeWidgetStyle.aurora => LucideIcons.sparkles,
        HomeWidgetStyle.vinyl => LucideIcons.disc3,
        HomeWidgetStyle.glass => LucideIcons.layers,
      };
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        Icon(icon, size: 14, color: c.mutedForeground),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 2.1,
            color: c.mutedForeground,
          ),
        ),
      ],
    );
  }
}

class _WidgetToggleTile extends StatelessWidget {
  const _WidgetToggleTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.subtleFill,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: c.foreground,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.5, color: c.mutedForeground),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: c.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
