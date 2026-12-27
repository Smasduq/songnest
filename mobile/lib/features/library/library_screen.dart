import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/playlist_mosaic.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../home/downloader_health_banner.dart';
import '../library/music_data_controller.dart';
import '../playlists/playlists_controller.dart';
import '../playlists/spotify_import_sheet.dart';
import 'downloaded_songs_view.dart';
import 'library_bento_grid.dart';

/// Unified Your Library hub:
/// - Persisted Filter pills (All, Playlists, Downloaded) + Liked shortcut
/// - Persisted Sort bar (Recents / Alphabetical / Artist) + List / Bento Grid toggle
/// - Dynamic song-count-driven Bento Grid (wide hero, tall feature, square cards)
/// - First-class Downloaded Songs collection card on All (no 1,000-song wall!)
/// - Organized, virtualized Downloaded Songs hub (filter, A–Z jump, Artists, Albums)
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.onPlayTracks,
    this.activeTrackId,
    this.playing = false,
  });

  final double topInset;
  final double bottomInset;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final void Function(List<Song> tracks, {bool shuffle})? onPlayTracks;
  final String? activeTrackId;
  final bool playing;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final viewState = ref.watch(libraryViewProvider);
    final viewCtrl = ref.read(libraryViewProvider.notifier);
    final filter = viewState.filter;
    final sort = viewState.sort;
    final gridMode = viewState.gridMode;
    final downloadsGroup = viewState.downloadsGroup;

    final data = ref.watch(musicDataProvider);
    final playlists = ref.watch(playlistsProvider).userPlaylists;
    final mode = ref.watch(backendModeProvider);
    final ctrl = ref.read(musicDataProvider.notifier);
    final navCtrl = ref.read(navigationProvider.notifier);

    final visible = List<Song>.from(data.visibleLibrary);
    if (sort == LibrarySort.title) {
      visible.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    } else if (sort == LibrarySort.artist) {
      visible.sort(
        (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
      );
    }

    final sortedPlaylists = List<UserPlaylist>.from(playlists);
    if (sort == LibrarySort.title) {
      sortedPlaylists.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    }

    if (data.loading) {
      return ListView(
        padding: EdgeInsets.fromLTRB(14, widget.topInset, 14, widget.bottomInset),
        children: const [
          SkeletonCard(),
          SizedBox(height: 10),
          SkeletonCard(),
        ],
      );
    }

    if (mode == BackendMode.customServer &&
        data.loadError != null &&
        visible.isEmpty &&
        sortedPlaylists.isEmpty) {
      return Padding(
        padding:
            EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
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

    final downloadCovers = visible
        .map((s) => s.coverUrl)
        .where((u) => u.trim().isNotEmpty)
        .toSet()
        .take(4)
        .toList();

    final isDownloadsOnly = filter == LibraryFilter.downloaded;

    // Build modular Bento items for All / Playlists grid mode.
    final bentoItems = <LibraryBentoItem>[
      LibraryBentoItem(
        id: 'liked',
        title: 'Liked Songs',
        subtitle:
            'Pinned · ${data.likedRows.length} ${data.likedRows.length == 1 ? 'song' : 'songs'}',
        songCount: data.likedRows.length,
        badge: 'Pinned',
        accentColor: const Color(0xFF7C3AED),
        artwork: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF450AF5),
                Color(0xFF8E8EE5),
                Color(0xFFC4EFD9),
              ],
            ),
          ),
          child: const Center(
            child: Icon(
              Icons.favorite_rounded,
              size: 36,
              color: Colors.white,
            ),
          ),
        ),
        onTap: () => navCtrl.go(AppPage.liked),
      ),
      if (filter == LibraryFilter.all)
        LibraryBentoItem(
          id: 'downloaded',
          title: 'Downloaded Songs',
          subtitle:
              'Offline · ${visible.length} ${visible.length == 1 ? 'song' : 'songs'}',
          songCount: visible.length,
          badge: 'Offline',
          accentColor: c.primary,
          artwork: downloadCovers.isNotEmpty
              ? LayoutBuilder(
                  builder: (_, box) => PlaylistMosaic(
                    covers: downloadCovers,
                    size: box.maxWidth,
                    borderRadius: 12,
                  ),
                )
              : Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        c.primary.withValues(alpha: 0.90),
                        c.accent.withValues(alpha: 0.70),
                      ],
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.download_done_rounded,
                      size: 36,
                      color: c.primaryForeground,
                    ),
                  ),
                ),
          onTap: () => viewCtrl.setFilter(LibraryFilter.downloaded),
          onQuickPlay: visible.isEmpty || widget.onPlayTracks == null
              ? null
              : () => widget.onPlayTracks!(visible, shuffle: false),
        ),
      for (final pl in sortedPlaylists)
        LibraryBentoItem(
          id: 'pl-${pl.id}',
          title: pl.name,
          subtitle:
              'Playlist · ${pl.trackCount} ${pl.trackCount == 1 ? 'song' : 'songs'}',
          songCount: pl.trackCount,
          badge: 'Playlist',
          artwork: LayoutBuilder(
            builder: (_, box) => PlaylistMosaic(
              covers: pl.covers,
              size: box.maxWidth,
              borderRadius: 12,
            ),
          ),
          onTap: () => navCtrl.openLocalPlaylist(pl.id),
        ),
    ];

    return RefreshIndicator(
      edgeOffset: widget.topInset,
      color: c.primary,
      backgroundColor: c.card,
      onRefresh: () async {
        await Future.wait([
          ctrl.refreshLibrary(),
          ref.read(playlistsProvider.notifier).loadInitial(),
        ]);
      },
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, widget.topInset, 14, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const DownloaderHealthBanner(),

                  // Filter pills (All / Playlists / Downloaded) + Quick Liked pill
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final item in [
                          (LibraryFilter.all, 'All'),
                          (LibraryFilter.playlists, 'Playlists'),
                          (
                            LibraryFilter.downloaded,
                            visible.isEmpty
                                ? 'Downloaded'
                                : 'Downloaded (${visible.length})',
                          ),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: BouncyTap(
                              haptic: true,
                              onTap: () => viewCtrl.setFilter(item.$1),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: filter == item.$1 ? c.primary : c.muted,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  item.$2,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: filter == item.$1
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: filter == item.$1
                                        ? c.primaryForeground
                                        : c.foreground,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        BouncyTap(
                          haptic: true,
                          onTap: () => navCtrl.go(AppPage.liked),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: c.muted,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.favorite_rounded,
                                  size: 13,
                                  color: c.primary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Liked (${data.likedRows.length})',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: c.foreground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 10),

                  // Sort & View toggle bar (persisted across tab switches & restarts)
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: viewCtrl.cycleSort,
                        style: TextButton.styleFrom(
                          foregroundColor: c.foreground,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.swap_vert_rounded, size: 20),
                        label: Text(
                          sort.label,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: viewCtrl.toggleGridMode,
                        tooltip: gridMode ? 'List view' : 'Grid view',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          gridMode
                              ? Icons.view_list_rounded
                              : Icons.grid_view_rounded,
                          size: 22,
                          color: c.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),

          // Either the organized Downloaded Songs Hub (when Downloaded filter is active)
          // or the Collections Hub (All / Playlists) with Bento Grid or clean List.
          if (isDownloadsOnly)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, widget.bottomInset),
              sliver: DownloadedSongsSliverHub(
                songs: visible,
                sort: sort,
                gridMode: gridMode,
                groupBy: downloadsGroup,
                onGroupByChanged: viewCtrl.setDownloadsGroup,
                onPlaySong: widget.onPlaySong,
                onPlayTracks: widget.onPlayTracks,
                onAddToQueue: widget.onAddToQueue,
                activeTrackId: widget.activeTrackId,
                playing: widget.playing,
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, widget.bottomInset),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (gridMode)
                      LibraryBentoGrid(items: bentoItems)
                    else ...[
                      _LibraryListRow(
                        title: 'Liked Songs',
                        subtitle:
                            'Playlist · ${data.likedRows.length} ${data.likedRows.length == 1 ? 'song' : 'songs'}',
                        pinned: true,
                        leading: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFF450AF5),
                                Color(0xFF8E8EE5),
                                Color(0xFFC4EFD9),
                              ],
                            ),
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            size: 26,
                            color: Colors.white,
                          ),
                        ),
                        onTap: () => navCtrl.go(AppPage.liked),
                      ),
                      if (filter == LibraryFilter.all)
                        _LibraryListRow(
                          title: 'Downloaded Songs',
                          subtitle:
                              'Offline · ${visible.length} ${visible.length == 1 ? 'song' : 'songs'} · Browse by artist, album or A–Z',
                          pinned: true,
                          leading: downloadCovers.isNotEmpty
                              ? PlaylistMosaic(
                                  covers: downloadCovers,
                                  size: 64,
                                  borderRadius: 10,
                                )
                              : Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        c.primary,
                                        c.accent,
                                      ],
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.download_done_rounded,
                                    size: 26,
                                    color: c.primaryForeground,
                                  ),
                                ),
                          trailing: visible.isNotEmpty &&
                                  widget.onPlayTracks != null
                              ? IconButton(
                                  onPressed: () => widget.onPlayTracks!(
                                    visible,
                                    shuffle: false,
                                  ),
                                  tooltip: 'Play Downloaded Songs',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.play_circle_filled_rounded,
                                    size: 30,
                                    color: c.primary,
                                  ),
                                )
                              : Icon(
                                  Icons.chevron_right_rounded,
                                  color: c.mutedForeground,
                                ),
                          onTap: () =>
                              viewCtrl.setFilter(LibraryFilter.downloaded),
                        ),
                      for (final pl in sortedPlaylists)
                        _LibraryListRow(
                          title: pl.name,
                          subtitle:
                              'Playlist · ${pl.trackCount} ${pl.trackCount == 1 ? 'song' : 'songs'}',
                          leading: PlaylistMosaic(
                            covers: pl.covers,
                            size: 64,
                            borderRadius: 10,
                          ),
                          onTap: () => navCtrl.openLocalPlaylist(pl.id),
                        ),
                    ],
                    const SizedBox(height: 10),
                    // Quick action row to Import Spotify playlist
                    _LibraryListRow(
                      title: 'Import from Spotify',
                      subtitle:
                          'Paste a public link or CSV (up to 5,000 tracks)',
                      leading: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: c.muted,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.link_rounded,
                          size: 26,
                          color: c.primary,
                        ),
                      ),
                      onTap: () async {
                        final id = await showSpotifyImportSheet(context, ref);
                        if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
                      },
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LibraryListRow extends StatelessWidget {
  const _LibraryListRow({
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.onTap,
    this.pinned = false,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget leading;
  final VoidCallback onTap;
  final bool pinned;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (pinned)
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Icon(
                            Icons.push_pin_rounded,
                            size: 14,
                            color: c.primary,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: c.mutedForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 6),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
