import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/songnest_theme.dart';
import 'song_artwork.dart';

/// Renders a 2×2 album cover mosaic for custom playlists, a single cover when
/// only 1 cover exists, or a vibrant theme-gradient music badge when empty.
class PlaylistMosaic extends StatelessWidget {
  const PlaylistMosaic({
    super.key,
    required this.covers,
    required this.size,
    this.borderRadius = 16,
  });

  final List<String> covers;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final clean = covers.where((u) => u.trim().isNotEmpty).toList();

    if (clean.isEmpty) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              c.primary.withValues(alpha: 0.85),
              c.accent.withValues(alpha: 0.78),
            ],
          ),
        ),
        alignment: Alignment.center,
        child: Icon(
          LucideIcons.listMusic,
          size: size * 0.36,
          color: c.primaryForeground,
        ),
      );
    }

    if (clean.length < 4) {
      return SongArtwork(
        url: clean.first,
        width: size,
        height: size,
        borderRadius: borderRadius,
      );
    }

    final half = size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: Column(
          children: [
            Row(
              children: [
                SongArtwork(url: clean[0], width: half, height: half, borderRadius: 0),
                SongArtwork(url: clean[1], width: half, height: half, borderRadius: 0),
              ],
            ),
            Row(
              children: [
                SongArtwork(url: clean[2], width: half, height: half, borderRadius: 0),
                SongArtwork(url: clean[3], width: half, height: half, borderRadius: 0),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
