import 'dart:ui';

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_controller.dart';
import '../../core/api/music_api_client.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/burst_button.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/marquee.dart';
import '../../shared/widgets/seek_bar.dart';
import '../../shared/widgets/song_artwork.dart';
import '../../shared/widgets/song_card.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../player/player_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';
import 'queue_list.dart';

/// Full-screen draggable Now Playing sheet with two detents (normal <->
/// fullscreen Queue), ambient blurred album art backdrop, swipeable artwork,
/// BurstButtons, Retry Match (`fresh=1`), and inline Lyrics slot.
class NowPlayingSheet extends ConsumerStatefulWidget {
  const NowPlayingSheet({
    super.key,
    required this.onClose,
    this.lyricsBuilder,
  });

  final VoidCallback onClose;
  final Widget Function(Song track)? lyricsBuilder;

  @override
  ConsumerState<NowPlayingSheet> createState() => _NowPlayingSheetState();
}

class _NowPlayingSheetState extends ConsumerState<NowPlayingSheet> {
  bool _showQueue = false;
  double _artDragX = 0;

  void _showSleepTimerSheet(BuildContext context) {
    final c = context.colors;
    final player = ref.read(playerProvider);
    final playerCtrl = ref.read(playerProvider.notifier);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.muted,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Sleep timer',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: c.foreground,
                  ),
                ),
                const SizedBox(height: 10),
                for (final mins in [15, 30, 45, 60])
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Icon(LucideIcons.timer, size: 18, color: c.primary),
                    title: Text(
                      '$mins minutes',
                      style: TextStyle(color: c.foreground),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      playerCtrl.setSleepTimer(Duration(minutes: mins));
                    },
                  ),
                ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: Icon(LucideIcons.disc3, size: 18, color: c.primary),
                  title: Text(
                    'End of current track',
                    style: TextStyle(color: c.foreground),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    playerCtrl.setSleepTimerEndOfTrack();
                  },
                ),
                if (player.hasSleepTimer)
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Icon(
                      LucideIcons.timerOff,
                      size: 18,
                      color: c.destructive,
                    ),
                    title: Text(
                      'Turn off timer',
                      style: TextStyle(color: c.destructive),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      playerCtrl.cancelSleepTimer();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _handleHeaderVerticalDrag(DragEndDetails details) {
    final nav = ref.read(navigationProvider);
    final navCtrl = ref.read(navigationProvider.notifier);
    final vy = details.velocity.pixelsPerSecond.dy;
    if (vy < -450) {
      navCtrl.setNowPlayingFull(true);
    } else if (vy > 450) {
      if (nav.nowPlayingFull) {
        navCtrl.setNowPlayingFull(false);
      } else {
        widget.onClose();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final nav = ref.watch(navigationProvider);
    final navCtrl = ref.read(navigationProvider.notifier);
    final player = ref.watch(playerProvider);
    final playerCtrl = ref.read(playerProvider.notifier);
    final time = ref.watch(playbackTimeProvider);
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);

    final track = player.currentTrack;
    final full = nav.nowPlayingFull;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    final activeDz = track != null ? (track.deezerId ?? dzOf(track)) : null;
    final dlKey = track != null ? 'np-${track.id}' : '';
    final dlState = track != null ? dlMap[dlKey]?.state : null;
    final downloading =
        dlState == DlState.working || dlState == DlState.queued;
    final downloaded = track != null &&
        (data.library.any((t) => t.id == track.id) ||
            (activeDz != null &&
                (data.libraryDz.contains(activeDz) ||
                    data.downloadedDz.contains(activeDz))));
    final liked = track != null && data.isLiked(track);

    final durSecs = time.durationSeconds > 0
        ? time.durationSeconds
        : (track?.duration.toDouble() ?? 0.0);

    return Positioned.fill(
      child: Stack(
        children: [
          // Dim backdrop
          GestureDetector(
            onTap: widget.onClose,
            child: ColoredBox(
              color: c.background.withValues(alpha: 0.65),
              child: const SizedBox.expand(),
            ),
          ),

          // Sheet body
          AnimatedPositioned(
            duration: context.reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            top: full ? 0 : topPad + 28,
            left: 0,
            right: 0,
            bottom: 0,
            child: ClipRRect(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(full ? 0 : 28),
              ),
              child: Material(
                color: c.background,
                child: Stack(
                  children: [
                    // Ambient blurred album cover wash
                    if (track != null && track.coverUrl.isNotEmpty)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ImageFiltered(
                                imageFilter: ImageFilter.blur(
                                  sigmaX: 48,
                                  sigmaY: 48,
                                ),
                                child: SongArtworkImage(
                                  url: track.coverUrl,
                                  fit: BoxFit.cover,
                                  color: Colors.black.withValues(alpha: 0.25),
                                  colorBlendMode: BlendMode.darken,
                                ),
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      c.background.withValues(alpha: 0.28),
                                      c.background.withValues(alpha: 0.66),
                                      c.background,
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Scrollable content
                    Column(
                      children: [
                        // Drag handle + top header bar
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragEnd: _handleHeaderVerticalDrag,
                          child: Padding(
                            padding: EdgeInsets.only(
                              top: full ? topPad + 10 : 10,
                              left: 14,
                              right: 14,
                              bottom: 4,
                            ),
                            child: Column(
                              children: [
                                Container(
                                  width: 54,
                                  height: 5.5,
                                  decoration: BoxDecoration(
                                    color: c.border,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    IconButton(
                                      onPressed: () => full
                                          ? navCtrl.setNowPlayingFull(false)
                                          : widget.onClose(),
                                      tooltip: full
                                          ? 'Exit fullscreen'
                                          : 'Close player',
                                      icon: Icon(
                                        LucideIcons.chevronDown,
                                        color: c.mutedForeground,
                                      ),
                                    ),
                                    Text(
                                      full ? 'QUEUE' : 'NOW PLAYING',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 2.8,
                                        color: c.mutedForeground,
                                      ),
                                    ),
                                    if (track != null && activeDz != null)
                                      IconButton(
                                        onPressed: () =>
                                            playerCtrl.retryMatch(),
                                        tooltip:
                                            'Not the right song? Try another match',
                                        icon: Icon(
                                          LucideIcons.refreshCw,
                                          size: 18,
                                          color: c.mutedForeground,
                                        ),
                                      )
                                    else
                                      const SizedBox(width: 48),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),

                        if (track == null)
                          const Expanded(
                            child: EmptyState(
                              icon: LucideIcons.music,
                              title: 'Nothing playing yet',
                              body: 'Pick a song and it shows up here.',
                            ),
                          )
                        else
                          Expanded(
                            child: ListView(
                              padding: EdgeInsets.fromLTRB(
                                22,
                                6,
                                22,
                                bottomPad + 24,
                              ),
                              children: [
                                if (!full) ...[
                                  // Swipeable hero square artwork
                                  GestureDetector(
                                    onHorizontalDragUpdate: (d) {
                                      setState(() => _artDragX =
                                          (_artDragX + d.delta.dx * 0.5)
                                              .clamp(-100.0, 100.0));
                                    },
                                    onHorizontalDragEnd: (d) {
                                      final vx = d.velocity.pixelsPerSecond.dx;
                                      if (_artDragX < -70 || vx < -500) {
                                        playerCtrl.next(manual: true);
                                      } else if (_artDragX > 70 || vx > 500) {
                                        playerCtrl.prev();
                                      }
                                      setState(() => _artDragX = 0);
                                    },
                                    onHorizontalDragCancel: () =>
                                        setState(() => _artDragX = 0),
                                    child: Transform.translate(
                                      offset: Offset(_artDragX, 0),
                                      child: Center(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 320,
                                          ),
                                          child: Container(
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(26),
                                              border: Border.all(
                                                color: c.primary
                                                    .withValues(alpha: 0.55),
                                                width: 2.0,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: c.primary
                                                      .withValues(alpha: 0.22),
                                                  blurRadius: 24,
                                                  offset: const Offset(0, 10),
                                                ),
                                              ],
                                            ),
                                            child: AspectRatio(
                                              aspectRatio: 1,
                                              child: SongArtwork(
                                                url: track.coverUrl,
                                                borderRadius: 24,
                                                iconSize: 56,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                ],

                                // Track info + BurstButtons
                                Row(
                                  children: [
                                    if (full) ...[
                                      SongArtwork(
                                        url: track.coverUrl,
                                        width: 54,
                                        height: 54,
                                        borderRadius: 14,
                                      ),
                                      const SizedBox(width: 12),
                                    ],
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          MarqueeText(
                                            text: track.title,
                                            style: TextStyle(
                                              fontSize: full ? 17 : 24,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: -0.4,
                                              color: c.foreground,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          MarqueeText(
                                            text:
                                                '${track.artist} · ${track.album}',
                                            style: TextStyle(
                                              fontSize: full ? 14 : 15.5,
                                              fontWeight: FontWeight.w600,
                                              color: c.mutedForeground,
                                            ),
                                          ),
                                          if (player.resolving ||
                                              player.buffering) ...[
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                SizedBox(
                                                  width: 12,
                                                  height: 12,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 1.8,
                                                    color: c.mutedForeground,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  player.resolving
                                                      ? 'FINDING THE SONG…'
                                                      : 'GETTING THE SONG READY…',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    letterSpacing: 2.0,
                                                    color: c.mutedForeground,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    BurstButton(
                                      label: 'Add to playlist',
                                      onAction: () => showAddToPlaylistSheet(
                                        context,
                                        ref,
                                        track,
                                      ),
                                      icon: Icon(
                                        LucideIcons.listPlus,
                                        size: full ? 20 : 22,
                                        color: c.foreground,
                                      ),
                                    ),
                                    BurstButton(
                                      label: liked ? 'Unlike' : 'Like',
                                      pressed: liked,
                                      burstOnActivateOnly: true,
                                      particleColor: const Color(0xFFF43F5E),
                                      onAction: () =>
                                          dataCtrl.toggleLike(track),
                                      icon: Icon(
                                        liked
                                            ? Icons.favorite_rounded
                                            : LucideIcons.heart,
                                        size: full ? 21 : 24,
                                        color: c.foreground,
                                      ),
                                    ),
                                    if (activeDz != null)
                                      BurstButton(
                                        label: downloaded
                                            ? 'Downloaded'
                                            : 'Download',
                                        busy: downloading,
                                        disabled: downloaded,
                                        onAction: () => dataCtrl.downloadSong(
                                          activeDz,
                                          dlKey,
                                        ),
                                        icon: Icon(
                                          downloaded
                                              ? LucideIcons.check
                                              : LucideIcons.download,
                                          size: full ? 21 : 24,
                                          color: c.foreground,
                                        ),
                                      ),
                                  ],
                                ),

                                const SizedBox(height: 16),

                                // Timestamps + SeekBar
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      formatTime(time.positionSeconds),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: c.mutedForeground,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      formatTime(durSecs),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: c.mutedForeground,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                SongnestSeekBar(
                                  value: durSecs > 0
                                      ? (time.positionSeconds / durSecs)
                                          .clamp(0.0, 1.0)
                                      : 0,
                                  durationSeconds: durSecs,
                                  barHeight: 7,
                                  onSeek: playerCtrl.seekToRatio,
                                ),

                                const SizedBox(height: 10),

                                // Transport controls
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    IconButton(
                                      onPressed: playerCtrl.toggleShuffle,
                                      tooltip: player.shuffle
                                          ? 'Shuffle on'
                                          : 'Shuffle off',
                                      icon: Icon(
                                        LucideIcons.shuffle,
                                        size: 20,
                                        color: player.shuffle
                                            ? c.foreground
                                            : c.mutedForeground,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      onPressed: playerCtrl.prev,
                                      tooltip: 'Previous track',
                                      icon: Icon(
                                        LucideIcons.skipBack,
                                        size: 24,
                                        color: c.foreground,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    SizedBox(
                                      width: 58,
                                      height: 58,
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
                                          size: 26,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    IconButton(
                                      onPressed: () =>
                                          playerCtrl.next(manual: true),
                                      tooltip: 'Next track',
                                      icon: Icon(
                                        LucideIcons.skipForward,
                                        size: 24,
                                        color: c.foreground,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      onPressed: playerCtrl.cycleRepeat,
                                      tooltip: 'Repeat: ${player.repeat.name}',
                                      icon: Icon(
                                        player.repeat == RepeatMode.one
                                            ? LucideIcons.repeat1
                                            : LucideIcons.repeat,
                                        size: 20,
                                        color: player.repeat == RepeatMode.off
                                            ? c.mutedForeground
                                            : c.foreground,
                                      ),
                                    ),
                                  ],
                                ),

                                if (!full) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    alignment: WrapAlignment.center,
                                    spacing: 4,
                                    runSpacing: 2,
                                    children: [
                                      TextButton.icon(
                                        onPressed: () => setState(
                                            () => _showQueue = !_showQueue),
                                        icon: Icon(
                                          LucideIcons.listMusic,
                                          size: 15,
                                          color: c.mutedForeground,
                                        ),
                                        label: Text(
                                          'QUEUE (${player.queuedCount})',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 1.8,
                                            color: c.mutedForeground,
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed:
                                            navCtrl.openFullScreenLyrics,
                                        icon: Icon(
                                          LucideIcons.micVocal,
                                          size: 15,
                                          color: c.mutedForeground,
                                        ),
                                        label: Text(
                                          'LYRICS',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 1.8,
                                            color: c.mutedForeground,
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: () =>
                                            _showSleepTimerSheet(context),
                                        icon: Icon(
                                          LucideIcons.moon,
                                          size: 15,
                                          color: player.hasSleepTimer
                                              ? c.primary
                                              : c.mutedForeground,
                                        ),
                                        label: Text(
                                          player.sleepTimerEndOfTrack
                                              ? 'END TRACK'
                                              : player.sleepTimerEndsAt != null
                                                  ? '${player.sleepTimerEndsAt!.difference(DateTime.now()).inMinutes.clamp(1, 99)}M'
                                                  : 'SLEEP',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 1.8,
                                            color: player.hasSleepTimer
                                                ? c.primary
                                                : c.mutedForeground,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed:
                                            playerCtrl.openSystemEqualizer,
                                        tooltip: 'System Equalizer',
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          LucideIcons.slidersHorizontal,
                                          size: 16,
                                          color: c.mutedForeground,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],

                                if (!full && widget.lyricsBuilder != null) ...[
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'LYRICS',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 2.2,
                                          color: c.mutedForeground,
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: navCtrl.openFullScreenLyrics,
                                        child: Text(
                                          'Expand',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: c.mutedForeground,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  widget.lyricsBuilder!(track),
                                ],

                                if (_showQueue || full) ...[
                                  const SizedBox(height: 16),
                                  const QueueList(),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
