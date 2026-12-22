import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_card.dart';
import '../home/downloader_health_banner.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';

/// Downloaded library screen with swipe-left Delete + 6s Undo toast.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
  });

  final double topInset;
  final double bottomInset;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(musicDataProvider);
    final mode = ref.watch(backendModeProvider);
    final ctrl = ref.read(musicDataProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);
    final visible = data.visibleLibrary;

    if (data.loading) {
      return ListView(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        children: const [
          SkeletonCard(),
          SizedBox(height: 10),
          SkeletonCard(),
        ],
      );
    }

    if (mode == BackendMode.customServer &&
        data.loadError != null &&
        visible.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: OfflineState(
          title: "Can't reach custom server",
          body: 'Your configured server is not responding.',
          detail: data.loadError,
          onRetry: () {
            ref.read(serverHealthProvider.notifier).boot();
            ctrl.refreshLibrary();
          },
          secondaryLabel: 'Switch to On-Device',
          onSecondary: () => ref
              .read(backendModeProvider.notifier)
              .setMode(BackendMode.standalone),
        ),
      );
    }

    if (visible.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: const EmptyState(
          icon: LucideIcons.library,
          variant: EmptyStateVariant.inline,
          title: 'Your library is empty',
          body:
              'Nothing downloaded yet — pick a song on Home or Search, then ⋯ → Download.',
        ),
      );
    }

    return RefreshIndicator(
      edgeOffset: topInset,
      onRefresh: ctrl.refreshLibrary,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        itemCount: visible.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return const DownloaderHealthBanner();
          final song = visible[index - 1];
          final mapKey = 'lib-${song.id}';
          final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;

          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SongCard(
              key: ValueKey(mapKey),
              song: song,
              downloadableDz: null,
              liked: data.isLiked(song),
              dl: dl.state,
              dlProgress: dl.progress,
              downloaded: true,
              active: song.id == activeTrackId,
              playing: playing,
              swipeLeft: SwipeLeftKind.delete,
              onToggleLike: () => ctrl.toggleLike(song),
              onDownload: () {},
              onDelete: () => ctrl.deleteSong(song),
              onSwipeLeft: () => ctrl.deleteSong(song),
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
