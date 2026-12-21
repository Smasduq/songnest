import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/music_api_client.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/marquee.dart';
import '../../shared/widgets/seek_bar.dart';
import '../player/player_controller.dart';
import 'lyrics_panel.dart';

/// Full-screen editorial synced lyrics view mirroring `web/src/pages/lyrics.tsx`
/// (`docs/screenshots/desktop-lyrics.png`) with ambient blurred cover wash,
/// edge fades, and compact bottom playback controls.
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

    return Material(
      color: c.background,
      child: Stack(
        children: [
          // Full-bleed blurred album artwork wash
          if (track != null && track.coverUrl.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 54, sigmaY: 54),
                      child: Opacity(
                        opacity: 0.28,
                        child: CachedNetworkImage(
                          imageUrl: track.coverUrl,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            c.background,
                            c.background.withValues(alpha: 0.3),
                            c.background,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          Column(
            children: [
              // Header
              Padding(
                padding: EdgeInsets.only(
                  top: topPad + 8,
                  left: 12,
                  right: 16,
                  bottom: 8,
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: onClose,
                      tooltip: 'Close lyrics',
                      icon: Icon(
                        LucideIcons.chevronDown,
                        color: c.mutedForeground,
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (track != null)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MarqueeText(
                              text: track.title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: c.foreground,
                              ),
                            ),
                            MarqueeText(
                              text: track.artist,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: c.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Expanded(
                        child: Text(
                          'Lyrics',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: c.foreground,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Main lyrics region
              if (track == null)
                const Expanded(
                  child: EmptyState(
                    icon: LucideIcons.micVocal,
                    title: 'No song playing',
                    body: 'Pick a song and its lyrics land here.',
                  ),
                )
              else ...[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: LyricsPanel(
                      track: track,
                      large: true,
                      edgeFade: true,
                    ),
                  ),
                ),

                // Compact bottom seek & play/pause bar
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad + 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formatTime(time.positionSeconds),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.mutedForeground,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            formatTime(durSecs),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.mutedForeground,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      SongnestSeekBar(
                        value: durSecs > 0
                            ? (time.positionSeconds / durSecs).clamp(0.0, 1.0)
                            : 0,
                        durationSeconds: durSecs,
                        barHeight: 5,
                        onSeek: playerCtrl.seekToRatio,
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed: playerCtrl.prev,
                            tooltip: 'Previous track',
                            icon: Icon(
                              LucideIcons.skipBack,
                              size: 22,
                              color: c.foreground,
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: FilledButton(
                              onPressed: playerCtrl.toggle,
                              style: FilledButton.styleFrom(
                                backgroundColor: c.primary,
                                foregroundColor: c.primaryForeground,
                                shape: const CircleBorder(),
                                padding: EdgeInsets.zero,
                              ),
                              child: Icon(
                                player.playing
                                    ? LucideIcons.pause
                                    : LucideIcons.play,
                                size: 22,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          IconButton(
                            onPressed: () => playerCtrl.next(manual: true),
                            tooltip: 'Next track',
                            icon: Icon(
                              LucideIcons.skipForward,
                              size: 22,
                              color: c.foreground,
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
