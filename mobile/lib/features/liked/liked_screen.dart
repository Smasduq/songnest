import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/music_api_client.dart';
import '../../core/models/music_models.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/song_card.dart';
import '../home/downloader_health_banner.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';

/// Liked Songs screen mirroring `page === "liked"` in `web/src/App.tsx`.
class LikedScreen extends ConsumerWidget {
  const LikedScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
    this.resolvingDz,
  });

  final double topInset;
  final double bottomInset;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;
  final int? resolvingDz;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(musicDataProvider);
    final ctrl = ref.read(musicDataProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);
    final songs = data.likedSongs;

    if (songs.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: const EmptyState(
          icon: LucideIcons.heart,
          variant: EmptyStateVariant.inline,
          title: 'Nothing liked yet',
          body: 'Use ⋯ → Like on any song and it lands here.',
        ),
      );
    }

    return RefreshIndicator(
      edgeOffset: topInset,
      onRefresh: ctrl.refreshLikes,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        itemCount: songs.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return const DownloaderHealthBanner();
          final song = songs[index - 1];
          final mapKey = 'liked-${song.id}';
          final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;
          final dz = dzOf(song);
          final downloaded = data.isDownloaded(song);
          final swipe =
              downloaded ? SwipeLeftKind.like : SwipeLeftKind.download;

          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SongCard(
              key: ValueKey(mapKey),
              song: song,
              downloadableDz: dz,
              liked: data.isLiked(song),
              dl: dl.state,
              dlProgress: dl.progress,
              downloaded: downloaded,
              active: song.id == activeTrackId,
              playing: playing,
              resolving: resolvingDz != null && dz == resolvingDz,
              swipeLeft: swipe,
              onToggleLike: () => ctrl.toggleLike(song),
              onDownload: () {
                if (dz != null) ctrl.downloadSong(dz, mapKey);
              },
              onSwipeLeft: () {
                if (swipe == SwipeLeftKind.like) {
                  ctrl.toggleLike(song);
                } else if (dz != null) {
                  ctrl.downloadSong(dz, mapKey);
                }
              },
              onAddToQueue: () => onAddToQueue(song),
              onAddToPlaylist: () => showAddToPlaylistSheet(context, ref, song),
              onPlay: () => onPlaySong(song),
            ),
          );
        },
      ),
    );
  }
}
