import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/models/music_models.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_card.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import 'downloader_health_banner.dart';

/// Home screen showing Deezer chart suggestions, downloader health banners,
/// pull-to-refresh, and offline/empty states.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onPlayHit,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
    this.resolvingDz,
  });

  final double topInset;
  final double bottomInset;
  final void Function(SearchHit hit) onPlayHit;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;
  final int? resolvingDz;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(musicDataProvider);
    final health = ref.watch(serverHealthProvider);
    final dlMap = ref.watch(downloadQueueProvider);
    final ctrl = ref.read(musicDataProvider.notifier);

    if (data.loading) {
      return ListView(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        children: const [
          SkeletonCard(),
          SizedBox(height: 10),
          SkeletonCard(),
          SizedBox(height: 10),
          SkeletonCard(),
        ],
      );
    }

    if (data.suggestions.isEmpty) {
      if (data.loadError != null || !health.isOnline) {
        return Padding(
          padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
          child: OfflineState(
            detail: data.loadError ?? health.lastError,
            onRetry: () {
              ref.read(serverHealthProvider.notifier).boot();
              ctrl.loadAll();
            },
          ),
        );
      }
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: const EmptyState(
          icon: LucideIcons.disc3,
          variant: EmptyStateVariant.inline,
          title: 'Nothing suggested yet',
          body: 'New picks appear here once the server responds.',
        ),
      );
    }

    return RefreshIndicator(
      edgeOffset: topInset,
      onRefresh: ctrl.loadAll,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        itemCount: data.suggestions.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return const DownloaderHealthBanner();
          final hit = data.suggestions[index - 1];
          final song = hit.toSong();
          final mapKey = 'sug-dz:${hit.dz}';
          final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;
          final downloaded = data.isDownloaded(song);
          final swipe =
              downloaded ? SwipeLeftKind.like : SwipeLeftKind.download;

          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SongCard(
              key: ValueKey(mapKey),
              song: song,
              downloadableDz: hit.dz,
              liked: data.isLiked(song),
              dl: dl.state,
              dlProgress: dl.progress,
              downloaded: downloaded,
              active: song.id == activeTrackId,
              playing: playing,
              resolving: resolvingDz != null && resolvingDz == hit.dz,
              swipeLeft: swipe,
              onToggleLike: () => ctrl.toggleLike(song),
              onDownload: () => ctrl.downloadSong(hit.dz, mapKey),
              onSwipeLeft: () => swipe == SwipeLeftKind.like
                  ? ctrl.toggleLike(song)
                  : ctrl.downloadSong(hit.dz, mapKey),
              onAddToQueue: () => onAddToQueue(song),
              onPlay: () => onPlayHit(hit),
            ),
          );
        },
      ),
    );
  }
}
