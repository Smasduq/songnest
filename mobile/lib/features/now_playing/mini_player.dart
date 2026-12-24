import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/marquee.dart';
import '../../shared/widgets/song_artwork.dart';
import '../player/player_controller.dart';

/// Compact mini-player sitting in the frosted bottom stack.
/// Supports horizontal swipe left/right to skip next/prev and tap to expand
/// `NowPlayingSheet`.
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
    final c = context.colors;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onOpen,
      onHorizontalDragUpdate: (d) {
        setState(() => _dragX = (_dragX + d.delta.dx * 0.45).clamp(-96.0, 96.0));
      },
      onHorizontalDragEnd: (d) {
        final vx = d.velocity.pixelsPerSecond.dx;
        if (_dragX < -60 || vx < -500) {
          ctrl.next(manual: true);
        } else if (_dragX > 60 || vx > 500) {
          ctrl.prev();
        }
        setState(() => _dragX = 0);
      },
      onHorizontalDragCancel: () => setState(() => _dragX = 0),
      child: Transform.translate(
        offset: Offset(_dragX, 0),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: c.primary.withValues(alpha: 0.55),
                    width: 1.6,
                  ),
                ),
                child: SongArtwork(
                  url: track.coverUrl,
                  width: 48,
                  height: 48,
                  borderRadius: 11.5,
                  iconSize: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MarqueeText(
                      text: track.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: c.foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (player.resolving || player.buffering)
                      Row(
                        children: [
                          SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.0,
                              color: c.primary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              player.resolving
                                  ? 'Finding the song…'
                                  : 'Getting the song ready…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: c.mutedForeground,
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      MarqueeText(
                        text: track.artist,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: c.mutedForeground,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 42,
                height: 42,
                child: FilledButton(
                  onPressed: ctrl.toggle,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.primaryForeground,
                    shape: const CircleBorder(),
                    padding: EdgeInsets.zero,
                  ),
                  child: Icon(
                    player.playing ? LucideIcons.pause : LucideIcons.play,
                    size: 19,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
