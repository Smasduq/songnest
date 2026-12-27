import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/playlist_mosaic.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_artwork.dart';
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
  Future<void> _openArtistBySummary(ArtistSummary artist) async {
    final navCtrl = ref.read(navigationProvider.notifier);
    if (artist.id > 0) {
      navCtrl.openArtist(artist);
      return;
    }
    try {
      final results =
          await ref.read(deezerClientProvider).searchArtists(artist.name);
      if (!mounted) return;
      if (results.isNotEmpty) {
        navCtrl.openArtist(results.first);
        return;
      }
    } catch (_) {
      // Fallback below.
    }
    if (!mounted) return;
    ref
        .read(toastProvider.notifier)
        .show("Couldn't load ${artist.name}'s artist page");
  }

  List<ArtistSummary> _suggestedArtistsFromSongs(
    List<Song> songs,
    List<ArtistSummary> followed,
  ) {
    final followedNames =
        followed.map((a) => a.name.trim().toLowerCase()).toSet();
    final counts = <String, int>{};
    final covers = <String, String>{};
    final displayNames = <String, String>{};
    for (final s in songs) {
      final raw = s.artist.split(RegExp(r',|&|feat\.?|ft\.?', caseSensitive: false)).first.trim();
      if (raw.isEmpty) continue;
      final key = raw.toLowerCase();
      if (followedNames.contains(key)) continue;
      counts[key] = (counts[key] ?? 0) + 1;
      displayNames.putIfAbsent(key, () => raw);
      if ((covers[key] ?? '').isEmpty && s.coverUrl.trim().isNotEmpty) {
        covers[key] = s.coverUrl;
      }
    }
    final keys = counts.keys.toList()
      ..sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));
    return keys
        .take(12)
        .map(
          (k) => ArtistSummary(
            id: 0,
            name: displayNames[k]!,
            pictureUrl: covers[k] ?? '',
          ),
        )
        .toList();
  }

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
    final followedArtists = ref.watch(followedArtistsProvider);
    final followCtrl = ref.read(followedArtistsProvider.notifier);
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

    final sortedArtists = List<ArtistSummary>.from(followedArtists);
    if (sort == LibrarySort.title || sort == LibrarySort.artist) {
      sortedArtists.sort(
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
    final isArtistsOnly = filter == LibraryFilter.artists;
    final suggestedArtists = _suggestedArtistsFromSongs(
      visible,
      followedArtists,
    );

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
      if (filter == LibraryFilter.all)
        for (final artist in sortedArtists)
          LibraryBentoItem(
            id: 'artist-${artist.id}-${artist.name}',
            title: artist.name,
            subtitle: 'Artist',
            songCount: 6,
            isCircular: true,
            artwork: SongArtwork(
              url: artist.pictureUrl,
              borderRadius: 999,
              iconSize: 32,
            ),
            onTap: () => _openArtistBySummary(artist),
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

                  // Filter pills (All / Playlists / Artists / Downloaded) + Quick Liked pill
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final item in [
                          (LibraryFilter.all, 'All'),
                          (LibraryFilter.playlists, 'Playlists'),
                          (
                            LibraryFilter.artists,
                            followedArtists.isEmpty
                                ? 'Artists'
                                : 'Artists (${followedArtists.length})',
                          ),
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

          // Organized Downloaded Songs Hub, Followed Artists Hub, or Collections Hub.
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
          else if (isArtistsOnly)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, widget.bottomInset),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (sortedArtists.isNotEmpty) ...[
                      Text(
                        'Following (${sortedArtists.length})',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: c.foreground,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (gridMode)
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: sortedArtists.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.78,
                          ),
                          itemBuilder: (_, idx) {
                            final artist = sortedArtists[idx];
                            return _CircularArtistGridTile(
                              artist: artist,
                              onTap: () => _openArtistBySummary(artist),
                            );
                          },
                        )
                      else
                        for (final artist in sortedArtists)
                          _LibraryListRow(
                            title: artist.name,
                            subtitle: 'Artist',
                            leading: ClipOval(
                              child: SongArtwork(
                                url: artist.pictureUrl,
                                width: 58,
                                height: 58,
                                borderRadius: 999,
                                iconSize: 24,
                              ),
                            ),
                            trailing: OutlinedButton(
                              onPressed: () => followCtrl.toggleFollow(artist),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: c.primary,
                                side: BorderSide(
                                  color: c.primary.withValues(alpha: 0.6),
                                ),
                                shape: const StadiumBorder(),
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              child: const Text(
                                'Following',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            onTap: () => _openArtistBySummary(artist),
                          ),
                      const SizedBox(height: 18),
                    ],
                    if (suggestedArtists.isNotEmpty) ...[
                      Text(
                        'Recommended from your library',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: c.foreground,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final artist in suggestedArtists)
                        _LibraryListRow(
                          title: artist.name,
                          subtitle: 'Artist · Tap to view top songs & albums',
                          leading: ClipOval(
                            child: SongArtwork(
                              url: artist.pictureUrl,
                              width: 54,
                              height: 54,
                              borderRadius: 999,
                              iconSize: 22,
                            ),
                          ),
                          trailing: OutlinedButton(
                            onPressed: () => followCtrl.toggleFollow(artist),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: c.foreground,
                              side: BorderSide(
                                color: c.border.withValues(alpha: 0.8),
                              ),
                              shape: const StadiumBorder(),
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            child: const Text(
                              'Follow',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          onTap: () => _openArtistBySummary(artist),
                        ),
                    ] else if (sortedArtists.isEmpty)
                      Column(
                        children: [
                          const EmptyState(
                            icon: Icons.person_add_alt_1_rounded,
                            variant: EmptyStateVariant.inline,
                            title: 'No followed artists yet',
                            body:
                                'Search for any artist and tap Follow to pin their circular profile here.',
                          ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: () => navCtrl.go(AppPage.search),
                            style: FilledButton.styleFrom(
                              backgroundColor: c.primary,
                              foregroundColor: c.primaryForeground,
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(Icons.search_rounded, size: 18),
                            label: const Text('Discover artists'),
                          ),
                        ],
                      ),
                  ],
                ),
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
                      if (filter == LibraryFilter.all)
                        for (final artist in sortedArtists)
                          _LibraryListRow(
                            title: artist.name,
                            subtitle: 'Artist',
                            leading: ClipOval(
                              child: SongArtwork(
                                url: artist.pictureUrl,
                                width: 64,
                                height: 64,
                                borderRadius: 999,
                                iconSize: 26,
                              ),
                            ),
                            onTap: () => _openArtistBySummary(artist),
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

class _CircularArtistGridTile extends StatelessWidget {
  const _CircularArtistGridTile({
    required this.artist,
    required this.onTap,
  });

  final ArtistSummary artist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return BouncyTap(
      haptic: true,
      onTap: onTap,
      child: Column(
        children: [
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: c.primary.withValues(alpha: 0.45),
                    width: 1.5,
                  ),
                ),
                child: ClipOval(
                  child: SongArtwork(
                    url: artist.pictureUrl,
                    borderRadius: 999,
                    iconSize: 32,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            artist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: c.foreground,
            ),
          ),
          Text(
            'Artist',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: c.mutedForeground,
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
