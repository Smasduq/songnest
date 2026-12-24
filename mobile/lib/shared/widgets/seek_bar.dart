import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/music_api_client.dart';
import '../../core/theme/songnest_theme.dart';
import '../../features/player/player_controller.dart';

/// Interactive seek bar with tap-to-seek and drag-with-floating-time-pill
/// mirroring `web/src/components/seek-bar.tsx`.
class SongnestSeekBar extends StatefulWidget {
  const SongnestSeekBar({
    super.key,
    required this.value,
    required this.durationSeconds,
    required this.onSeek,
    this.barHeight = 8,
    this.showTimePill = true,
  });

  final double value;
  final double durationSeconds;
  final ValueChanged<double> onSeek;
  final double barHeight;
  final bool showTimePill;

  @override
  State<SongnestSeekBar> createState() => _SongnestSeekBarState();
}

class _SongnestSeekBarState extends State<SongnestSeekBar> {
  double? _dragRatio;

  double _ratioForDx(double dx, double width) =>
      width <= 0 ? 0 : (dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ratio = (_dragRatio ?? widget.value).clamp(0.0, 1.0);
    final dragging = _dragRatio != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final pillLeft = (ratio.clamp(0.08, 0.92) * width) - 24;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            widget.onSeek(_ratioForDx(d.localPosition.dx, width));
          },
          onHorizontalDragStart: (d) {
            setState(() => _dragRatio = _ratioForDx(d.localPosition.dx, width));
          },
          onHorizontalDragUpdate: (d) {
            setState(() => _dragRatio = _ratioForDx(d.localPosition.dx, width));
          },
          onHorizontalDragEnd: (_) {
            final finalRatio = _dragRatio;
            setState(() => _dragRatio = null);
            if (finalRatio != null) widget.onSeek(finalRatio);
          },
          onHorizontalDragCancel: () => setState(() => _dragRatio = null),
          child: SizedBox(
            height: widget.barHeight + 22,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: [
                if (dragging && widget.showTimePill && widget.durationSeconds > 0)
                  Positioned(
                    top: -26,
                    left: pillLeft.clamp(0.0, (width - 48).clamp(0.0, width)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.foreground,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        formatTime(ratio * widget.durationSeconds),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: c.background,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                Container(
                  height: widget.barHeight,
                  width: width,
                  decoration: BoxDecoration(
                    color: c.foreground.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: c.border.withValues(alpha: 0.45),
                      width: 1.0,
                    ),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: ratio,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [c.primary, c.accent],
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
                if (dragging || widget.barHeight >= 6)
                  Positioned(
                    left: (ratio * width - (dragging ? 8 : 6))
                        .clamp(0.0, (width - (dragging ? 16 : 12)).clamp(0.0, width)),
                    child: Container(
                      width: dragging ? 16 : 12,
                      height: dragging ? 16 : 12,
                      decoration: BoxDecoration(
                        color: c.foreground,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.primary, width: 2.0),
                        boxShadow: [
                          BoxShadow(
                            color: c.primary.withValues(alpha: 0.4),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Thin seek bar between `MiniPlayer` and `MobileNav` (shown only when
/// playing with valid duration, mirroring `web/src/components/mobile-seek-bar.tsx`).
class MobileSeekBar extends ConsumerWidget {
  const MobileSeekBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final time = ref.watch(playbackTimeProvider);
    final dur = time.durationSeconds;
    if (!playing || dur <= 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: SongnestSeekBar(
        value: (time.positionSeconds / dur).clamp(0.0, 1.0),
        durationSeconds: dur,
        barHeight: 4.5,
        showTimePill: false,
        onSeek: (r) => ref.read(playerProvider.notifier).seekToRatio(r),
      ),
    );
  }
}
