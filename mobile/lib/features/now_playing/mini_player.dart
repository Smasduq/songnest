import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/marquee.dart';
import '../../shared/widgets/seek_bar.dart';
import '../../shared/widgets/song_artwork.dart';
import '../library/music_data_controller.dart';
import '../player/player_controller.dart';

/// Floating mini-player docked above the bottom nav bar.
/// Renders as an optical Liquid Glass capsule in Liquid Glass mode, and as
/// the original solid artwork-tinted Spotify card in Classic mode.
class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  double _dragX = 0;

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final track = player.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final ctrl = ref.read(playerProvider.notifier);
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    final liked = data.isLiked(track);
    final c = context.colors;
    final isLiquid = context.isLiquidGlass;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final cardTint = c.artworkTint != null
        ? Color.alphaBlend(
            c.artworkTint!.withValues(alpha: 0.52),
            const Color(0xFF282828),
          )
        : const Color(0xFF282828);

    final fgTitle =
        isLiquid && !isDark ? c.foreground : Colors.white;
    final fgSub =
        isLiquid && !isDark ? c.mutedForeground : const Color(0xFFB3B3B3);

    final innerContent = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 4, 6),
          child: Row(
            children: [
              SongArtwork(
                url: track.coverUrl,
                width: 40,
                height: 40,
                borderRadius: isLiquid ? 10 : 4,
                iconSize: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MarqueeText(
                      text: track.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                        color: fgTitle,
                      ),
                    ),
                    const SizedBox(height: 1),
                    if (player.resolving || player.buffering)
                      Row(
                        children: [
                          SizedBox(
                            width: 11,
                            height: 11,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: c.primary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Loading…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: fgSub,
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      MarqueeText(
                        text: track.artist,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: fgSub,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  dataCtrl.toggleLike(track);
                },
                tooltip: liked ? 'Unlike' : 'Like',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  liked
                      ? Icons.check_circle_rounded
                      : Icons.add_circle_rounded,
                  size: 25,
                  color: liked ? c.primary : fgTitle,
                ),
              ),
              IconButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  ctrl.toggle();
                },
                tooltip: player.playing ? 'Pause' : 'Play',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  player.playing
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 30,
                  color: fgTitle,
                ),
              ),
            ],
          ),
        ),
        const MobileSeekBar(),
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(isLiquid ? 16 : 18, 0, isLiquid ? 16 : 18, 4),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        onHorizontalDragUpdate: (d) {
          setState(
            () => _dragX = (_dragX + d.delta.dx * 0.45).clamp(-96.0, 96.0),
          );
        },
        onHorizontalDragEnd: (d) {
          final vx = d.velocity.pixelsPerSecond.dx;
          if (_dragX < -60 || vx < -500) {
            HapticFeedback.lightImpact();
            ctrl.next(manual: true);
          } else if (_dragX > 60 || vx > 500) {
            HapticFeedback.lightImpact();
            ctrl.prev();
          }
          setState(() => _dragX = 0);
        },
        onHorizontalDragCancel: () => setState(() => _dragX = 0),
        child: Transform.translate(
          offset: Offset(_dragX, 0),
          child: isLiquid
              ? LiquidGlassSurface(
                  borderRadius: BorderRadius.circular(22),
                  tintColor: c.artworkTint ?? (isDark ? const Color(0xFF1A1C24) : Colors.white),
                  tintOpacity: isDark ? 0.36 : 0.50,
                  chromatic: 0.45,
                  specular: 1.0,
                  useBackdropShader: true,
                  showShadow: true,
                  child: innerContent,
                )
              : ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    color: cardTint,
                    child: innerContent,
                  ),
                ),
        ),
      ),
    );
  }
}
