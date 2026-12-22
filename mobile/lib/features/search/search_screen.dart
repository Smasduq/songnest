import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/glass_container.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_artwork.dart';
import '../../shared/widgets/song_card.dart';
import '../home/downloader_health_banner.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';
import 'search_controller.dart';

/// Search results view + live autocomplete dropdown overlay.
class SearchScreen extends ConsumerWidget {
  const SearchScreen({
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
    final search = ref.watch(searchControllerProvider);
    final searchCtrl = ref.read(searchControllerProvider.notifier);
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    final health = ref.watch(serverHealthProvider);
    final mode = ref.watch(backendModeProvider);
    final dlMap = ref.watch(downloadQueueProvider);

    Widget body;
    if (search.searching) {
      body = ListView(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        children: const [
          SkeletonCard(),
          SizedBox(height: 10),
          SkeletonCard(),
        ],
      );
    } else if (search.hits.isEmpty) {
      if (search.searchFailed || !health.isOnline) {
        final isCustom = mode == BackendMode.customServer;
        body = Padding(
          padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
          child: OfflineState(
            title: isCustom ? "Can't reach custom server" : "You're offline",
            body: isCustom
                ? 'Your configured server is not responding.'
                : 'Check your internet connection and try searching again.',
            detail: search.searchError ??
                (search.query.trim().isEmpty
                    ? health.lastError
                    : 'No reply for “${search.query.trim()}”.'),
            onRetry: () {
              ref.read(serverHealthProvider.notifier).boot();
              searchCtrl.runSearch();
            },
            secondaryLabel: isCustom ? 'Switch to On-Device' : null,
            onSecondary: isCustom
                ? () => ref
                    .read(backendModeProvider.notifier)
                    .setMode(BackendMode.standalone)
                : null,
          ),
        );
      } else if (search.query.trim().isEmpty) {
        body = Padding(
          padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
          child: const EmptyState(
            icon: LucideIcons.searchX,
            variant: EmptyStateVariant.inline,
            title: 'Search for a song or artist',
            body: 'Results land here — try a title, artist, or album.',
          ),
        );
      } else {
        body = Padding(
          padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
          child: EmptyState(
            icon: LucideIcons.searchX,
            variant: EmptyStateVariant.inline,
            title: 'No results',
            body:
                'Nothing matched “${search.query.trim()}” — check the spelling or try another song.',
          ),
        );
      }
    } else {
      body = ListView.builder(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        itemCount: search.hits.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return const DownloaderHealthBanner();
          final hit = search.hits[index - 1];
          final song = hit.toSong();
          final mapKey = 'hit-dz:${hit.dz}';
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
              onToggleLike: () => dataCtrl.toggleLike(song),
              onDownload: () => dataCtrl.downloadSong(hit.dz, mapKey),
              onSwipeLeft: () => swipe == SwipeLeftKind.like
                  ? dataCtrl.toggleLike(song)
                  : dataCtrl.downloadSong(hit.dz, mapKey),
              onAddToQueue: () => onAddToQueue(song),
              onAddToPlaylist: () => showAddToPlaylistSheet(context, ref, song),
              onPlay: () => onPlayHit(hit),
            ),
          );
        },
      );
    }

    return Stack(
      children: [
        Positioned.fill(child: body),
        if (search.showSuggestions)
          Positioned(
            top: topInset - 4,
            left: 12,
            right: 12,
            child: _AutocompleteDropdown(
              loading: search.autocompleteLoading,
              suggestions: search.autocomplete,
              onPick: (hit) {
                FocusScope.of(context).unfocus();
                searchCtrl.pickSuggestion(hit);
              },
            ),
          ),
      ],
    );
  }
}

class _AutocompleteDropdown extends StatelessWidget {
  const _AutocompleteDropdown({
    required this.loading,
    required this.suggestions,
    required this.onPick,
  });

  final bool loading;
  final List<SearchHit> suggestions;
  final void Function(SearchHit) onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GlassContainer(
      borderRadius: BorderRadius.circular(20),
      opacity: 0.94,
      sigma: 24,
      border: Border.all(color: c.border.withValues(alpha: 0.5)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 300),
        child: loading && suggestions.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Searching…',
                  style: TextStyle(fontSize: 13.5, color: c.mutedForeground),
                ),
              )
            : ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: suggestions.length,
                separatorBuilder: (_, _) => Divider(
                  height: 1,
                  color: c.border.withValues(alpha: 0.25),
                ),
                itemBuilder: (context, i) {
                  final hit = suggestions[i];
                  return InkWell(
                    onTap: () => onPick(hit),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          SongArtwork(
                            url: hit.cover,
                            width: 36,
                            height: 36,
                            borderRadius: 8,
                            iconSize: 16,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  hit.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: c.foreground,
                                  ),
                                ),
                                Text(
                                  '${hit.artist} · ${hit.album}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            LucideIcons.search,
                            size: 14,
                            color: c.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
