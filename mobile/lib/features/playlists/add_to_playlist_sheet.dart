import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/playlist_mosaic.dart';
import '../../shared/widgets/song_artwork.dart';
import 'playlists_controller.dart';

/// Opens a bottom sheet letting the user add `song` to an existing offline
/// playlist or create a brand-new playlist on the spot.
Future<void> showAddToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  Song song,
) async {
  final c = context.colors;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _AddToPlaylistSheet(song: song),
  );
}

/// Dialog helper to create a new offline playlist.
Future<int?> showCreatePlaylistDialog(
  BuildContext context,
  WidgetRef ref, {
  String? initialName,
}) async {
  final ctrl = TextEditingController(text: initialName ?? '');
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) {
      final c = ctx.colors;
      return AlertDialog(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          initialName == null ? 'New playlist' : 'Rename playlist',
          style: TextStyle(color: c.foreground, fontWeight: FontWeight.w600),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(color: c.foreground),
          decoration: const InputDecoration(
            hintText: 'Playlist name',
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: c.mutedForeground)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: c.primary,
              foregroundColor: c.primaryForeground,
              shape: const StadiumBorder(),
            ),
            child: Text(initialName == null ? 'Create' : 'Save'),
          ),
        ],
      );
    },
  );
  ctrl.dispose();
  if (name == null || name.isEmpty) return null;
  if (initialName != null) return 0; // caller handles rename
  return ref.read(playlistsProvider.notifier).createPlaylist(name);
}

class _AddToPlaylistSheet extends ConsumerWidget {
  const _AddToPlaylistSheet({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final playlists = ref.watch(playlistsProvider).userPlaylists;
    final ctrl = ref.read(playlistsProvider.notifier);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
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
                  url: song.coverUrl,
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
                        'Add to playlist',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.foreground,
                        ),
                      ),
                      Text(
                        '${song.title} · ${song.artist}',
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
            const SizedBox(height: 14),
            BouncyTap(
              haptic: true,
              onTap: () async {
                final newId = await showCreatePlaylistDialog(context, ref);
                if (newId != null && newId > 0) {
                  final list = ref.read(playlistsProvider).userPlaylists;
                  final created = list.cast<UserPlaylist?>().firstWhere(
                        (p) => p?.id == newId,
                        orElse: () => null,
                      );
                  await ctrl.addSongToPlaylist(
                    newId,
                    created?.name ?? 'Playlist',
                    song,
                  );
                  if (context.mounted) Navigator.pop(context);
                }
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.primary.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: c.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        LucideIcons.plus,
                        size: 18,
                        color: c.primaryForeground,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Create new playlist',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: c.foreground,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No playlists yet — create your first one above!',
                  style: TextStyle(fontSize: 13, color: c.mutedForeground),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (ctx, i) {
                    final pl = playlists[i];
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      leading: PlaylistMosaic(
                        covers: pl.covers,
                        size: 44,
                        borderRadius: 10,
                      ),
                      title: Text(
                        pl.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: c.foreground,
                        ),
                      ),
                      subtitle: Text(
                        '${pl.trackCount} ${pl.trackCount == 1 ? 'song' : 'songs'}',
                        style: TextStyle(
                          fontSize: 12,
                          color: c.mutedForeground,
                        ),
                      ),
                      trailing: Icon(
                        LucideIcons.plusCircle,
                        size: 18,
                        color: c.primary,
                      ),
                      onTap: () async {
                        await ctrl.addSongToPlaylist(pl.id, pl.name, song);
                        if (context.mounted) Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
