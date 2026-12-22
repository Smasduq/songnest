import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/glass_container.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_artwork.dart';
import '../../shared/widgets/song_card.dart';
import '../home/downloader_health_banner.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';
import 'search_controller.dart';

/// Multi-tab Search results (Songs, Albums, Artists, Playlists) + recent search
/// history + live autocomplete dropdown overlay.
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
    final c = context.colors;
    final search = ref.watch(searchControllerProvider);
    final searchCtrl = ref.read(searchControllerProvider.notifier);
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    final health = ref.watch(serverHealthProvider);
    final mode = ref.watch(backendModeProvider);
    final navCtrl = ref.read(navigationProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);

    Widget body;
    if (search.searching) {
      body = ListView(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        children: const [
          SkeletonCard(),
          SizedBox(height: 10),
          SkeletonCard(),
          SizedBox(height: 10),
          SkeletonCard(),
        ],
      );
    } else if (!search.hasAnyResults) {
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
        body = ListView(
          padding: EdgeInsets.fromLTRB(16, topInset, 16, bottomInset),
          children: [
            if (search.history.isNotEmpty) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'RECENT SEARCHES',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2.2,
                      color: c.mutedForeground,
                    ),
                  ),
                  TextButton(
                    onPressed: searchCtrl.clearHistory,
                    child: Text(
                      'Clear',
                      style: TextStyle(fontSize: 12.5, color: c.primary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in search.history)
                    InputChip(
                      label: Text(q),
                      labelStyle: TextStyle(fontSize: 13, color: c.foreground),
                      backgroundColor: c.card,
                      side: BorderSide(color: c.border.withValues(alpha: 0.5)),
                      shape: const StadiumBorder(),
                      onPressed: () {
                        FocusScope.of(context).unfocus();
                        searchCtrl.runSearch(q);
                      },
                      onDeleted: () => searchCtrl.removeHistory(q),
                      deleteIconColor: c.mutedForeground,
                    ),
                ],
              ),
              const SizedBox(height: 24),
            ],
            const EmptyState(
              icon: LucideIcons.search,
              buddyMood: VinylBuddyMood.searching,
              variant: EmptyStateVariant.inline,
              title: 'Search songs, albums, artists & playlists',
              body: 'Type anything above to explore the full catalog.',
            ),
          ],
        );
      } else {
        body = Padding(
          padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
          child: EmptyState(
            icon: LucideIcons.searchX,
            buddyMood: VinylBuddyMood.searching,
            variant: EmptyStateVariant.inline,
            title: 'No results',
            body:
                'Nothing matched “${search.query.trim()}” — check the spelling or try another search.',
          ),
        );
      }
    } else {
      body = ListView(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        children: [
          const DownloaderHealthBanner(),
          // Filter tabs
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final item in [
                  (SearchTab.songs, 'Songs (${search.hits.length})'),
                  (SearchTab.albums, 'Albums (${search.albums.length})'),
                  (SearchTab.artists, 'Artists (${search.artists.length})'),
                  (SearchTab.playlists, 'Playlists (${search.playlists.length})'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: BouncyTap(
                      haptic: true,
                      onTap: () => searchCtrl.setTab(item.$1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: search.tab == item.$1 ? c.primary : c.card,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: search.tab == item.$1
                                ? c.primary
                                : c.border.withValues(alpha: 0.55),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          item.$2,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: search.tab == item.$1
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: search.tab == item.$1
                                ? c.primaryForeground
                                : c.foreground,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (search.tab == SearchTab.songs) ...[
            if (search.hits.isEmpty)
              const EmptyState(
                icon: LucideIcons.music,
                variant: EmptyStateVariant.inline,
                title: 'No songs matched',
                body: 'Try switching to Albums, Artists, or Playlists.',
              )
            else
              for (final hit in search.hits)
                Builder(
                  builder: (context) {
                    final song = hit.toSong();
                    final mapKey = 'hit-dz:${hit.dz}';
                    final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;
                    final downloaded = data.isDownloaded(song);
                    final swipe = downloaded
                        ? SwipeLeftKind.like
                        : SwipeLeftKind.download;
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
                        onAddToPlaylist: () =>
                            showAddToPlaylistSheet(context, ref, song),
                        onPlay: () => onPlayHit(hit),
                      ),
                    );
                  },
                ),
          ] else if (search.tab == SearchTab.albums) ...[
            if (search.albums.isEmpty)
              const EmptyState(
                icon: LucideIcons.disc3,
                variant: EmptyStateVariant.inline,
                title: 'No albums matched',
                body: 'Try another search term.',
              )
            else
              for (final alb in search.albums)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: BouncyTap(
                    haptic: true,
                    onTap: () => navCtrl.openAlbum(alb),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(18),
                        border:
                            Border.all(color: c.border.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        children: [
                          SongArtwork(
                            url: alb.coverUrl,
                            width: 56,
                            height: 56,
                            borderRadius: 14,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  alb.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: c.foreground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${alb.artist}${alb.trackCount > 0 ? ' · ${alb.trackCount} tracks' : ''}',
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
                          Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                            color: c.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ] else if (search.tab == SearchTab.artists) ...[
            if (search.artists.isEmpty)
              const EmptyState(
                icon: LucideIcons.userRound,
                variant: EmptyStateVariant.inline,
                title: 'No artists matched',
                body: 'Try another search term.',
              )
            else
              for (final art in search.artists)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: BouncyTap(
                    haptic: true,
                    onTap: () => navCtrl.openArtist(art),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(18),
                        border:
                            Border.all(color: c.border.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        children: [
                          SongArtwork(
                            url: art.pictureUrl,
                            width: 56,
                            height: 56,
                            borderRadius: 28,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  art.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: c.foreground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  art.albumCount > 0
                                      ? '${art.albumCount} albums'
                                      : 'Artist',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: c.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                            color: c.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ] else ...[
            if (search.playlists.isEmpty)
              const EmptyState(
                icon: LucideIcons.listMusic,
                variant: EmptyStateVariant.inline,
                title: 'No playlists matched',
                body: 'Try another search term.',
              )
            else
              for (final pl in search.playlists)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: BouncyTap(
                    haptic: true,
                    onTap: () => navCtrl.openCuratedPlaylist(pl),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(18),
                        border:
                            Border.all(color: c.border.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        children: [
                          SongArtwork(
                            url: pl.coverUrl,
                            width: 56,
                            height: 56,
                            borderRadius: 14,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pl.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: c.foreground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${pl.creator}${pl.trackCount > 0 ? ' · ${pl.trackCount} songs' : ''}',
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
                          Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                            color: c.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ],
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
