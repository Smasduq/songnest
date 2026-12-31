import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/music_api_client.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/marquee.dart';
import '../../shared/widgets/song_artwork.dart';
import '../player/player_controller.dart';
import '../share/share_card_sheet.dart';
import 'lyrics_panel.dart';

/// Authentic Spotify full-screen lyrics view:
/// - Solid vibrant artwork-extracted background canvas (zero muddy blur)
/// - Centered bold white track title & artist + circular translucent collapse
/// - Oversized bold white active/past lines & dark-ink upcoming lines
/// - Minimal white Spotify seek bar + pure white circular Play/Pause control
class FullScreenLyricsScreen extends ConsumerWidget {
  const FullScreenLyricsScreen({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final player = ref.watch(playerProvider);
    final playerCtrl = ref.read(playerProvider.notifier);
    final time = ref.watch(playbackTimeProvider);
    final track = player.currentTrack;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    final durSecs = time.durationSeconds > 0
        ? time.durationSeconds
        : (track?.duration.toDouble() ?? 0.0);
    final progress = durSecs > 0
        ? (time.positionSeconds / durSecs).clamp(0.0, 1.0)
        : 0.0;
    final lyricsGlassBg = ref.watch(lyricsGlassBackgroundProvider);
    final hasCover = track != null && track.coverUrl.isNotEmpty;
    final surfaceColor = spotifyLyricsSurfaceColor(c.artworkTint);
    final bgColor = lyricsGlassBg
        ? const Color(0xFF0A0A0D)
        : surfaceColor;

    return Material(
      color: bgColor,
      child: Stack(
        children: [
          if (lyricsGlassBg) ...[
            // Song artwork (visible through the glass blur)
            if (hasCover)
              Positioned.fill(
                child: IgnorePointer(
                  child: SongArtworkImage(
                    url: track.coverUrl,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            // Glass overlay matching nav bar style
            Positioned.fill(
              child: IgnorePointer(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 64, sigmaY: 64),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A0A0D)
                          .withValues(alpha: 0.82),
                    ),
                  ),
                ),
              ),
            ),
          ],
          Column(
            children: [
            // Spotify top bar: circular dismiss + centered title/artist
            Padding(
              padding: EdgeInsets.only(
                top: topPad + 10,
                left: 16,
                right: 16,
                bottom: 8,
              ),
              child: Row(
                children: [
                  Material(
                    color: Colors.black.withValues(alpha: 0.24),
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: IconButton(
                      onPressed: onClose,
                      tooltip: 'Close lyrics',
                      constraints:
                          const BoxConstraints(minWidth: 38, minHeight: 38),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 26,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: track != null
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: SizedBox(
                                  width: 40,
                                  height: 40,
                                  child: hasCover
                                      ? SongArtworkImage(
                                          url: track.coverUrl,
                                          fit: BoxFit.cover,
                                        )
                                      : const DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: Color(0xFF2A2A2E),
                                          ),
                                          child: Icon(
                                            Icons.music_note_rounded,
                                            size: 20,
                                            color: Colors.white54,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    MarqueeText(
                                      text: track.title,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.2,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    MarqueeText(
                                      text: track.artist,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white.withValues(alpha: 0.80),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : const Text(
                            'Lyrics',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                  ),
                  if (track != null)
                    Material(
                      color: Colors.black.withValues(alpha: 0.24),
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: IconButton(
                        onPressed: () => showShareLyricsSheet(
                          context,
                          track: track,
                          lines: [track.title, track.artist],
                          seedColor: c.artworkTint,
                        ),
                        tooltip: 'Share lyrics PNG',
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(
                          Icons.share_rounded,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 38),
                ],
              ),
            ),

            // Main Spotify lyrics scroll area
            if (track == null)
              const Expanded(
                child: EmptyState(
                  icon: Icons.lyrics_rounded,
                  title: 'No song playing',
                  body: 'Pick a song and its lyrics land here.',
                ),
              )
            else ...[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: LyricsPanel(
                    track: track,
                    large: true,
                    onColoredSurface: true,
                    edgeFade: true,
                    onShareLines: (lines, activeIdx) => showShareLyricsSheet(
                      context,
                      track: track,
                      lines: lines,
                      initialIndex: activeIdx < 0 ? 0 : activeIdx,
                      seedColor: c.artworkTint,
                    ),
                  ),
                ),
              ),

              // Minimal Spotify white seek bar & circular white Play/Pause
              Padding(
                padding: EdgeInsets.fromLTRB(22, 6, 22, bottomPad + 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.26),
                        thumbColor: Colors.white,
                        overlayColor: Colors.white.withValues(alpha: 0.16),
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                        trackShape: const RectangularSliderTrackShape(),
                      ),
                      child: Slider(
                        value: progress,
                        onChanged: playerCtrl.seekToRatio,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formatTime(time.positionSeconds),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.84),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            formatTime(durSecs),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.84),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          onPressed: playerCtrl.prev,
                          tooltip: 'Previous track',
                          icon: const Icon(
                            Icons.skip_previous_rounded,
                            size: 34,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 22),
                        SizedBox(
                          width: 60,
                          height: 60,
                          child: FilledButton(
                            onPressed: playerCtrl.toggle,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                              shape: const CircleBorder(),
                              padding: EdgeInsets.zero,
                            ),
                            child: Icon(
                              player.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 34,
                            ),
                          ),
                        ),
                        const SizedBox(width: 22),
                        IconButton(
                          onPressed: () => playerCtrl.next(manual: true),
                          tooltip: 'Next track',
                          icon: const Icon(
                            Icons.skip_next_rounded,
                            size: 34,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
      ),
    );
  }
}
