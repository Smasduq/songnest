import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/playlist_mosaic.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_artwork.dart';
import '../../shared/widgets/song_card.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';
import '../playlists/playlists_controller.dart';
import '../playlists/spotify_import_sheet.dart';
import 'downloader_health_banner.dart';

/// Redesigned Songnest Homepage featuring:
/// - Time-of-day greeting
/// - Quick-Access 2-column grid (Liked Songs, Downloads, top playlists)
/// - Genre / Mood filter chips
/// - Jump Back In (Recently Played) horizontal shelf
/// - Your Playlists horizontal shelf with "+ New" button & 2×2 mosaics
/// - Featured Curated Playlists carousel
/// - Trending Now list with Play All & Shuffle actions
class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onPlayHit,
    required this.onPlaySong,
    required this.onPlayTracks,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
    this.resolvingDz,
  });

  final double topInset;
  final double bottomInset;
  final void Function(SearchHit hit) onPlayHit;
  final void Function(Song song) onPlaySong;
  final void Function(List<Song> tracks, {bool shuffle}) onPlayTracks;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;
  final int? resolvingDz;

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final data = ref.watch(musicDataProvider);
    final discovery = ref.watch(playlistsProvider);
    final discoveryCtrl = ref.read(playlistsProvider.notifier);
    final health = ref.watch(serverHealthProvider);
    final mode = ref.watch(backendModeProvider);
    final navCtrl = ref.read(navigationProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);

    final activeHits = discovery.genreTracks.isNotEmpty
        ? discovery.genreTracks
        : data.suggestions;

    if (data.loading && activeHits.isEmpty && discovery.userPlaylists.isEmpty) {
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

    final isOfflineNoData = activeHits.isEmpty &&
        discovery.featuredPlaylists.isEmpty &&
        discovery.userPlaylists.isEmpty &&
        discovery.recentlyPlayed.isEmpty &&
        (discovery.homeError != null ||
            data.suggestionsError != null ||
            data.loadError != null ||
            !health.isOnline);

    if (isOfflineNoData) {
      final isCustom = mode == BackendMode.customServer;
      final errDetail = discovery.homeError ??
          data.suggestionsError ??
          data.loadError ??
          health.lastError;
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: OfflineState(
          title: isCustom ? "Can't reach custom server" : "You're offline",
          body: isCustom
              ? 'Your configured server is not responding.'
              : 'Connect to the internet to browse playlists & trending tracks, or listen to your downloaded library.',
          detail: errDetail,
          onRetry: () {
            ref.read(serverHealthProvider.notifier).boot();
            dataCtrl.loadAll();
            discoveryCtrl.loadInitial();
          },
          secondaryLabel:
              isCustom ? 'Switch to On-Device' : 'Open Your Library',
          onSecondary: isCustom
              ? () => ref
                  .read(backendModeProvider.notifier)
                  .setMode(BackendMode.standalone)
              : () => navCtrl.go(AppPage.library),
        ),
      );
    }

    // Build quick-access 2-col tiles (Liked Songs, Downloads, + up to 4 playlists)
    final quickTiles = <Widget>[
      _QuickTile(
        title: 'Liked Songs',
        subtitle: '${data.likedRows.length} songs',
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c.primary, c.accent],
            ),
          ),
          child: Icon(
            Icons.favorite_rounded,
            size: 20,
            color: c.primaryForeground,
          ),
        ),
        onTap: () => navCtrl.go(AppPage.liked),
      ),
      _QuickTile(
        title: 'Downloads',
        subtitle: '${data.visibleLibrary.length} offline',
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: c.primary.withValues(alpha: 0.16),
          ),
          child: Icon(
            LucideIcons.download,
            size: 20,
            color: c.primary,
          ),
        ),
        onTap: () => navCtrl.go(AppPage.library),
      ),
      for (final pl in discovery.userPlaylists.take(4))
        _QuickTile(
          title: pl.name,
          subtitle: '${pl.trackCount} songs',
          leading: PlaylistMosaic(
            covers: pl.covers,
            size: 48,
            borderRadius: 12,
          ),
          onTap: () => navCtrl.openLocalPlaylist(pl.id),
        ),
      if (discovery.userPlaylists.length < 2)
        _QuickTile(
          title: 'New Playlist',
          subtitle: 'Create offline',
          leading: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: c.muted,
            ),
            child: Icon(LucideIcons.plus, size: 20, color: c.foreground),
          ),
          onTap: () async {
            final id = await showCreatePlaylistDialog(context, ref);
            if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
          },
        ),
    ];

    return RefreshIndicator(
      edgeOffset: topInset,
      onRefresh: () async {
        await Future.wait([
          dataCtrl.loadAll(),
          discoveryCtrl.loadInitial(),
        ]);
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(12, topInset, 12, bottomInset),
        children: [
          const DownloaderHealthBanner(),

          // Greeting header
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _greeting(),
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.7,
                          color: c.foreground,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Pick a vibe or jump straight into your playlists',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: c.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
                BouncyTap(
                  haptic: true,
                  onTap: () async {
                    final id = await showCreatePlaylistDialog(context, ref);
                    if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          c.primary.withValues(alpha: 0.24),
                          c.accent.withValues(alpha: 0.16),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: c.primary.withValues(alpha: 0.65),
                        width: 1.7,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.plus, size: 15, color: c.primary),
                        const SizedBox(width: 5),
                        Text(
                          'Playlist',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: c.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Quick-Access 2-column grid
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.85,
            children: quickTiles,
          ),

          const SizedBox(height: 16),

          // Genre / Mood filter chips
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kHomeGenres.length,
              separatorBuilder: (_, _) => const SizedBox(width: 9),
              itemBuilder: (context, idx) {
                final genre = kHomeGenres[idx];
                final selected = discovery.selectedGenre.id == genre.id;
                return BouncyTap(
                  haptic: true,
                  onTap: () => discoveryCtrl.selectGenre(genre),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      gradient: selected
                          ? LinearGradient(
                              colors: [c.primary, c.accent],
                            )
                          : null,
                      color: selected ? null : c.card,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected
                            ? c.primary
                            : c.border.withValues(alpha: 0.8),
                        width: 1.7,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      genre.label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600,
                        color: selected ? c.primaryForeground : c.foreground,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Recently Played ("Jump back in")
          if (discovery.recentlyPlayed.isNotEmpty) ...[
            const SizedBox(height: 20),
            _SectionHeader(
              title: 'JUMP BACK IN',
              trailingText: 'Recently played',
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 162,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: discovery.recentlyPlayed.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  final song = discovery.recentlyPlayed[i];
                  return BouncyTap(
                    haptic: true,
                    onTap: () => onPlaySong(song),
                    child: SizedBox(
                      width: 114,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SongArtwork(
                            url: song.coverUrl,
                            width: 114,
                            height: 114,
                            borderRadius: 18,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: c.foreground,
                            ),
                          ),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          // Your Custom Offline Playlists + Spotify Import
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _SectionHeader(
                  title: 'YOUR PLAYLISTS',
                  actionLabel: '+ New',
                  onAction: () async {
                    final id = await showCreatePlaylistDialog(context, ref);
                    if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
                  },
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () async {
                  final id = await showSpotifyImportSheet(context, ref);
                  if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
                },
                icon: const Icon(LucideIcons.link2, size: 15),
                label: const Text('Import Spotify'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (discovery.userPlaylists.isEmpty)
            BouncyTap(
              haptic: true,
              onTap: () async {
                final id = await showSpotifyImportSheet(context, ref);
                if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
              },
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: c.border.withValues(alpha: 0.6)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        LucideIcons.listMusic,
                        color: c.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bring a Spotify playlist',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: c.foreground,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Paste a Spotify link or CSV to import tracks into Songnest.',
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
            )
          else ...[
            SizedBox(
              height: 174,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: discovery.userPlaylists.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final pl = discovery.userPlaylists[i];
                  return StaggeredPopIn(
                    index: i,
                    child: BouncyTap(
                      haptic: true,
                      onTap: () => navCtrl.openLocalPlaylist(pl.id),
                      child: SizedBox(
                        width: 128,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PlaylistMosaic(
                              covers: pl.covers,
                              size: 128,
                              borderRadius: 20,
                            ),
                            const SizedBox(height: 7),
                            Text(
                              pl.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: c.foreground,
                              ),
                            ),
                            Text(
                              '${pl.trackCount} ${pl.trackCount == 1 ? 'song' : 'songs'}',
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          // Curated Featured Playlists carousel
          if (discovery.featuredPlaylists.isNotEmpty) ...[
            const SizedBox(height: 20),
            _SectionHeader(
              title: discovery.selectedGenre.id == 0
                  ? 'FEATURED PLAYLISTS'
                  : '${discovery.selectedGenre.label.toUpperCase()} PLAYLISTS',
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 184,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: discovery.featuredPlaylists.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final pl = discovery.featuredPlaylists[i];
                  return StaggeredPopIn(
                    index: i,
                    child: BouncyTap(
                      haptic: true,
                      onTap: () => navCtrl.openCuratedPlaylist(pl),
                      child: SizedBox(
                        width: 136,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Stack(
                              children: [
                                SongArtwork(
                                  url: pl.coverUrl,
                                  width: 136,
                                  height: 136,
                                  borderRadius: 20,
                                ),
                                Positioned(
                                  right: 8,
                                  bottom: 8,
                                  child: Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: c.primary,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.25),
                                          blurRadius: 6,
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      LucideIcons.play,
                                      size: 14,
                                      color: c.primaryForeground,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            Text(
                              pl.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: c.foreground,
                              ),
                            ),
                            Text(
                              '${pl.creator}${pl.trackCount > 0 ? ' · ${pl.trackCount} songs' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          const SizedBox(height: 20),

          // Trending Now / Selected Genre Tracks Header + Play All / Shuffle
          Row(
            children: [
              Expanded(
                child: Text(
                  discovery.selectedGenre.id == 0
                      ? 'TRENDING NOW'
                      : 'TOP ${discovery.selectedGenre.label.toUpperCase()}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.2,
                    color: c.mutedForeground,
                  ),
                ),
              ),
              if (activeHits.isNotEmpty) ...[
                TextButton.icon(
                  onPressed: () => onPlayTracks(
                    activeHits.map((h) => h.toSong()).toList(),
                    shuffle: false,
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: c.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(LucideIcons.play, size: 14),
                  label: const Text(
                    'Play all',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  onPressed: () => onPlayTracks(
                    activeHits.map((h) => h.toSong()).toList(),
                    shuffle: true,
                  ),
                  tooltip: 'Shuffle trending',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(LucideIcons.shuffle, size: 15, color: c.mutedForeground),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),

          if (discovery.loadingGenre && activeHits.isEmpty) ...[
            const SkeletonCard(),
            const SizedBox(height: 10),
            const SkeletonCard(),
          ] else if (activeHits.isEmpty)
            const EmptyState(
              icon: LucideIcons.disc3,
              variant: EmptyStateVariant.inline,
              title: 'Nothing trending right now',
              body: 'Pull down to refresh or try another genre.',
            )
          else
            for (final hit in activeHits)
              Builder(
                builder: (context) {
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
        ],
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return BouncyTap(
      haptic: true,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              c.card,
              c.muted.withValues(alpha: 0.45),
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: c.border.withValues(alpha: 0.78),
            width: 1.6,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: c.foreground,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: c.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.trailingText,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? trailingText;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 2.0,
              color: c.mutedForeground,
            ),
          ),
          if (actionLabel != null && onAction != null)
            GestureDetector(
              onTap: onAction,
              child: Text(
                actionLabel!,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: c.primary,
                ),
              ),
            )
          else if (trailingText != null)
            Text(
              trailingText!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.mutedForeground.withValues(alpha: 0.85),
              ),
            ),
        ],
      ),
    );
  }
}
