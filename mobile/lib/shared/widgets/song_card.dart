import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/music_api_client.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import 'eq_bars.dart';
import 'liquid_glass.dart';
import 'song_artwork.dart';

enum DlState { idle, queued, working, done, error }

/// Context-dependent swipe-left action matching `web/src/components/song-card.tsx`:
/// library deletes, downloaded songs elsewhere like/unlike, others download.
enum SwipeLeftKind { download, delete, like }

class SongCard extends StatefulWidget {
  const SongCard({
    super.key,
    required this.song,
    required this.downloadableDz,
    required this.liked,
    required this.dl,
    required this.dlProgress,
    required this.downloaded,
    this.active = false,
    this.playing = false,
    this.resolving = false,
    required this.swipeLeft,
    required this.onToggleLike,
    required this.onDownload,
    this.onDelete,
    required this.onSwipeLeft,
    required this.onAddToQueue,
    this.onAddToPlaylist,
    required this.onPlay,
    this.localOnly = false,
  });

  final Song song;
  final int? downloadableDz;
  final bool liked;
  final DlState dl;
  final int dlProgress;
  final bool downloaded;
  final bool active;
  final bool playing;
  final bool resolving;
  final SwipeLeftKind swipeLeft;
  final VoidCallback onToggleLike;
  final VoidCallback onDownload;
  final VoidCallback? onDelete;
  final VoidCallback onSwipeLeft;
  final VoidCallback onAddToQueue;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback onPlay;
  final bool localOnly;

  @override
  State<SongCard> createState() => _SongCardState();
}

class _SongCardState extends State<SongCard>
    with SingleTickerProviderStateMixin {
  static const double _commitPx = 90.0;
  static const double _hysteresisPx = 78.0;
  static const double _revealPx = 20.0;

  late final AnimationController _snapCtrl;
  double _dragX = 0;
  double _snapFrom = 0;
  bool _edgeStart = false;
  String? _crossed; // 'left' | 'right' | null
  DateTime _lastSwipeCommit = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _snapCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        final t = Curves.easeOutBack.transform(_snapCtrl.value);
        setState(() {
          _dragX = _snapFrom * (1 - t);
        });
      });
  }

  @override
  void dispose() {
    _snapCtrl.dispose();
    super.dispose();
  }

  bool get _tapBlocked =>
      DateTime.now().difference(_lastSwipeCommit).inMilliseconds < 500;

  void _onDragStart(DragStartDetails details) {
    _snapCtrl.stop();
    // Left 40px belongs to edge-swipe-back (matches SongCard edgeStartRef).
    _edgeStart = details.globalPosition.dx < 40;
    _crossed = null;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_edgeStart) return;
    final next = (_dragX + details.delta.dx * 0.65).clamp(-132.0, 132.0);
    if (_crossed == null) {
      if (next < -_commitPx) {
        _crossed = 'left';
        HapticFeedback.mediumImpact();
      } else if (next > _commitPx) {
        _crossed = 'right';
        HapticFeedback.mediumImpact();
      }
    } else if (_crossed == 'left' && next > -_hysteresisPx) {
      _crossed = null;
    } else if (_crossed == 'right' && next < _hysteresisPx) {
      _crossed = null;
    }
    setState(() => _dragX = next);
  }

  void _onDragEnd(DragEndDetails details) {
    if (_edgeStart) {
      _edgeStart = false;
      _animateSnapBack();
      return;
    }
    final vx = details.velocity.pixelsPerSecond.dx;
    if (_dragX > _commitPx || vx > 600) {
      _lastSwipeCommit = DateTime.now();
      widget.onAddToQueue();
    } else if (_dragX < -_commitPx || vx < -600) {
      _lastSwipeCommit = DateTime.now();
      if (widget.swipeLeft == SwipeLeftKind.download) {
        final canDownload = widget.downloadableDz != null &&
            (widget.dl == DlState.idle || widget.dl == DlState.error);
        if (canDownload) widget.onSwipeLeft();
      } else {
        widget.onSwipeLeft();
      }
    }
    _crossed = null;
    _animateSnapBack();
  }

  void _animateSnapBack() {
    if (_dragX.abs() < 0.5) {
      setState(() => _dragX = 0);
      return;
    }
    _snapFrom = _dragX;
    _snapCtrl.forward(from: 0);
  }

  Future<void> _openContextMenu() async {
    if (_tapBlocked) return;
    HapticFeedback.selectionClick();
    final c = context.colors;
    final canDownload = widget.downloadableDz != null &&
        widget.dl != DlState.working &&
        widget.dl != DlState.queued &&
        !widget.downloaded;

    final dlLabel = switch (widget.dl) {
      DlState.working => 'Downloading ${widget.dlProgress}%',
      DlState.queued => 'Queued',
      _ when widget.downloaded => 'Downloaded',
      DlState.error => 'Retry download',
      _ => 'Download',
    };

    await showLiquidGlassModalSheet<void>(
      context: context,
      borderRadius: 24,
      builder: (sheetCtx) {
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
                Row(
                  children: [
                    SongArtwork(
                      url: widget.song.coverUrl,
                      width: 44,
                      height: 44,
                      borderRadius: 12,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                              color: c.foreground,
                            ),
                          ),
                          Text(
                            '${widget.song.artist} · ${widget.song.album}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(color: c.border.withValues(alpha: 0.4), height: 1),
                const SizedBox(height: 6),
                _MenuTile(
                  icon: widget.liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  label: widget.liked ? 'Unlike' : 'Like',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    widget.onToggleLike();
                  },
                ),
                _MenuTile(
                  icon: widget.downloaded
                      ? Icons.check_circle_rounded
                      : Icons.download_for_offline_rounded,
                  label: dlLabel,
                  enabled: canDownload,
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    widget.onDownload();
                  },
                ),
                _MenuTile(
                  icon: Icons.queue_music_rounded,
                  label: 'Add to queue',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    widget.onAddToQueue();
                  },
                ),
                if (widget.onAddToPlaylist != null)
                  _MenuTile(
                    icon: Icons.playlist_add_rounded,
                    label: 'Add to playlist',
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      widget.onAddToPlaylist?.call();
                    },
                  ),
                if (widget.onDelete != null)
                  _MenuTile(
                    icon: Icons.delete_rounded,
                    label: 'Delete',
                    destructive: true,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      widget.onDelete?.call();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rightReveal = (_dragX / _revealPx).clamp(0.0, 1.0);
    final leftReveal = (-_dragX / _revealPx).clamp(0.0, 1.0);

    final IconData leftIcon = switch (widget.swipeLeft) {
      SwipeLeftKind.delete => Icons.delete_rounded,
      SwipeLeftKind.like => Icons.favorite_rounded,
      SwipeLeftKind.download => Icons.download_for_offline_rounded,
    };

    return Stack(
      children: [
        // Swipe-right reveal pill (Add to queue)
        if (rightReveal > 0)
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Opacity(
                opacity: rightReveal,
                child: Transform.scale(
                  scale: 0.7 + 0.3 * rightReveal,
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 96,
                    decoration: BoxDecoration(
                      color: c.primary,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 18),
                    child: Icon(
                      LucideIcons.listPlus,
                      size: 20,
                      color: c.primaryForeground,
                    ),
                  ),
                ),
              ),
            ),
          ),

        // Swipe-left reveal pill (Delete / Like / Download)
        if (leftReveal > 0)
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: Opacity(
                opacity: leftReveal,
                child: Transform.scale(
                  scale: 0.7 + 0.3 * leftReveal,
                  alignment: Alignment.centerRight,
                  child: Container(
                    width: 108,
                    decoration: BoxDecoration(
                      color: widget.swipeLeft == SwipeLeftKind.delete
                          ? c.destructive
                          : c.primary,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 18),
                    child: Icon(
                      leftIcon,
                      size: 20,
                      color: widget.swipeLeft == SwipeLeftKind.delete
                          ? c.destructiveForeground
                          : c.primaryForeground,
                    ),
                  ),
                ),
              ),
            ),
          ),

        // Foreground draggable Spotify-style Noir song row
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: _onDragUpdate,
          onHorizontalDragEnd: _onDragEnd,
          onHorizontalDragCancel: _animateSnapBack,
          onLongPress: _openContextMenu,
          child: Transform.translate(
            offset: Offset(_dragX, 0),
            child: Container(
              decoration: BoxDecoration(
                color: widget.active
                    ? c.muted.withValues(alpha: 0.45)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  splashColor: c.subtleFill,
                  highlightColor: c.subtleFill,
                  onTap: () {
                    if (!_tapBlocked) widget.onPlay();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        // Authentic Spotify 48x48 4px-radius cover
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                SongArtwork(
                                  url: widget.song.coverUrl,
                                  width: 48,
                                  height: 48,
                                  borderRadius: 4,
                                ),
                                if (widget.resolving)
                                  ColoredBox(
                                    color: c.background.withValues(alpha: 0.65),
                                    child: Center(
                                      child: SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                          color: c.primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (widget.active && !widget.resolving)
                                  EqChip(playing: widget.playing),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),

                        // Title, artist · album, duration
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.song.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: widget.active
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  letterSpacing: -0.2,
                                  color: widget.active
                                      ? c.primary
                                      : c.foreground,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  if (widget.downloaded &&
                                      widget.dl != DlState.working &&
                                      widget.dl != DlState.queued)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 5),
                                      child: Container(
                                        width: 14,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: c.primary,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          Icons.arrow_downward_rounded,
                                          size: 11,
                                          color: c.primaryForeground,
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: Text(
                                      '${widget.song.artist} · ${widget.song.album}${widget.localOnly ? ' · local only' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w400,
                                        color: c.mutedForeground,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                formatTime(widget.song.duration),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 0.6,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: c.mutedForeground
                                      .withValues(alpha: 0.78),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(width: 4),

                      // Status indicators
                      if (widget.liked)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            Icons.favorite_rounded,
                            size: 19,
                            color: c.primary,
                          ),
                        ),
                      if (widget.dl == DlState.working)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CustomPaint(
                              painter: _ProgressRingPainter(
                                progress: widget.dlProgress / 100.0,
                                trackColor:
                                    c.foreground.withValues(alpha: 0.16),
                                fillColor: c.primary,
                              ),
                            ),
                          ),
                        ),
                      if (widget.dl == DlState.queued)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.clock,
                                size: 13,
                                color: c.mutedForeground,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'Queued',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: c.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (widget.dl == DlState.error)
                        IconButton(
                          onPressed: widget.onDownload,
                          tooltip: 'Retry download',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            LucideIcons.rotateCcw,
                            size: 15,
                            color: c.mutedForeground,
                          ),
                        ),
                      IconButton(
                        onPressed: _openContextMenu,
                        tooltip: 'More actions',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.more_vert_rounded,
                          size: 22,
                          color: c.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  _ProgressRingPainter({
    required this.progress,
    required this.trackColor,
    required this.fillColor,
  });

  final double progress;
  final Color trackColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 2.4) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8;
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      fillPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter old) =>
      old.progress != progress || old.fillColor != fillColor;
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = !enabled
        ? c.mutedForeground.withValues(alpha: 0.45)
        : destructive
            ? c.destructive
            : c.foreground;
    return ListTile(
      enabled: enabled,
      onTap: enabled ? onTap : null,
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(icon, size: 18, color: fg),
      title: Text(
        label,
        style: TextStyle(fontSize: 14.5, color: fg, fontWeight: FontWeight.w500),
      ),
    );
  }
}
