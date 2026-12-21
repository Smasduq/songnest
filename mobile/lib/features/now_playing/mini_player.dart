import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/marquee.dart';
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: track.coverUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: track.coverUrl,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: 44,
                        height: 44,
                        color: c.muted,
                        alignment: Alignment.center,
                        child: Icon(
                          LucideIcons.music,
                          size: 18,
                          color: c.mutedForeground,
                        ),
                      ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MarqueeText(
                      text: track.title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.foreground,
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
                              strokeWidth: 1.6,
                              color: c.mutedForeground,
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
                                fontSize: 12,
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
                          fontSize: 12.5,
                          color: c.mutedForeground,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 38,
                height: 38,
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
                    size: 17,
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
