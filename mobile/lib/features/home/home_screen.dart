import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../core/platform/platform_utils.dart';
import '../../core/api/music_api_client.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/glass_container.dart';
import '../../shared/widgets/liquid_glass.dart';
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

/// Home screen modeled directly after `NaimishTrivedi/SpotifyUIApp`'s
/// `HomeContent.kt` and wired 100% to Songnest's real on-device/server engine:
/// - Pure `#000000` canvas with centered brand wordmark + quick Search/Settings
/// - Solid `#1ED760` 20px-rounded `HighlightCard` with elevated cover art
/// - 4-column underline `TabRow` with 5px `#1ED760` rounded-bottom indicator
/// - Tall `0.78`-aspect `18px`-rounded portrait cards with bottom-right white play button
/// - Clean `Playlist` track section with circular play badge, duration, like & full actions
class HomeScreen extends ConsumerStatefulWidget {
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

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const _tabs = ['Trending', 'Playlists', 'Recent', 'Offline'];
  int _selectedTabIndex = 0;

  @override
  Widget build(BuildContext context) {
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
        padding: EdgeInsets.fromLTRB(16, widget.topInset + 12, 16, widget.bottomInset),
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
        padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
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

    // Hero highlight item (prefers top featured playlist, else top trending track)
    final heroPlaylist = discovery.featuredPlaylists.isNotEmpty
        ? discovery.featuredPlaylists.first
        : null;
    final heroHit = activeHits.isNotEmpty ? activeHits.first : null;
    final heroBadge = heroPlaylist != null ? 'Featured Playlist' : 'Trending Now';
    final heroTitle = heroPlaylist?.title ?? heroHit?.title ?? 'Songnest';
    final heroSubtitle =
        heroPlaylist?.creator ?? heroHit?.artist ?? 'Your music, offline & online';
    final heroCover = heroPlaylist?.coverUrl ?? heroHit?.cover ?? '';

    return RefreshIndicator(
      edgeOffset: widget.topInset + 10,
      color: c.primary,
      backgroundColor: c.card,
      onRefresh: () async {
        await Future.wait([
          dataCtrl.loadAll(),
          discoveryCtrl.loadInitial(),
        ]);
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          widget.topInset + 10,
          16,
          widget.bottomInset + 12,
        ),
        children: [
          const DownloaderHealthBanner(),

          if (!isDesktop) ...[
            // Centered Brand Header + Settings action (Search lives in bottom nav & Library)
            Row(
              children: [
                const SizedBox(width: 40),
                Expanded(
                  child: GestureDetector(
                    onTap: () => navCtrl.go(AppPage.account),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SongnestLogoMark(size: 32),
                        const SizedBox(width: 8),
                        Text(
                          'Songnest',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                            color: c.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                LiquidGlassIconButton(
                  onPressed: navCtrl.openSettings,
                  tooltip: 'Settings',
                  icon: Icons.settings_rounded,
                  iconSize: 21,
                  iconColor: c.foreground,
                ),
              ],
            ),
          ],

          const SizedBox(height: 16),

          // Signature SpotifyUIApp HighlightCard (solid #1ED760 20dp rounded banner)
          BouncyTap(
            haptic: true,
            onTap: () {
              if (heroPlaylist != null) {
                navCtrl.openCuratedPlaylist(heroPlaylist);
              } else if (heroHit != null) {
                widget.onPlayHit(heroHit);
              }
            },
            child: SizedBox(
              height: 148,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 132,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(18, 14, 144, 14),
                      decoration: BoxDecoration(
                        color: c.primary,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            heroBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            heroTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 21,
                              height: 1.12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            heroSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 12,
                    child: Container(
                      width: 124,
                      height: 138,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: SongArtwork(
                        url: heroCover,
                        width: 124,
                        height: 138,
                        borderRadius: 18,
                        iconSize: 38,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 22),

          // Signature SpotifyUIApp 4-column underline TabRow
          Row(
            children: [
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selectedTabIndex = i),
                    child: Column(
                      children: [
                        Text(
                          _tabs[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: _selectedTabIndex == i
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: _selectedTabIndex == i
                                ? c.foreground
                                : c.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: _selectedTabIndex == i
                                ? c.primary
                                : Colors.transparent,
                            borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 20),

          // Tall SpotifyUIApp Portrait Carousel (0.78 aspect, 18dp radius, white bottom-right play icon)
          _buildPortraitCarousel(
            context: context,
            data: data,
            discovery: discovery,
            navCtrl: navCtrl,
          ),

          const SizedBox(height: 16),

          // Quick playlist actions (+ New Playlist, Import Spotify, Genre filter)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isDesktop ? 480 : double.infinity),
            child: Row(
            children: [
              Expanded(
                child: context.isLiquidGlass
                    ? BouncyTap(
                        haptic: true,
                        onTap: () async {
                          final id =
                              await showCreatePlaylistDialog(context, ref);
                          if (id != null && id > 0) {
                            navCtrl.openLocalPlaylist(id);
                          }
                        },
                        child: LiquidGlassSurface(
                          borderRadius: BorderRadius.circular(999),
                          useBackdropShader: false,
                          showShadow: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_circle_rounded,
                                size: 18,
                                color: c.primary,
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  'New Playlist',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: c.foreground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : OutlinedButton.icon(
                        onPressed: () async {
                          final id =
                              await showCreatePlaylistDialog(context, ref);
                          if (id != null && id > 0) {
                            navCtrl.openLocalPlaylist(id);
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.foreground,
                          side: BorderSide(color: c.border),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                        icon: Icon(
                          Icons.add_circle_rounded,
                          size: 18,
                          color: c.primary,
                        ),
                        label: const Text(
                          'New Playlist',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: context.isLiquidGlass
                    ? BouncyTap(
                        haptic: true,
                        onTap: () async {
                          final id =
                              await showSpotifyImportSheet(context, ref);
                          if (id != null && id > 0) {
                            navCtrl.openLocalPlaylist(id);
                          }
                        },
                        child: LiquidGlassSurface(
                          borderRadius: BorderRadius.circular(999),
                          tintColor: c.primary,
                          tintOpacity: 0.14,
                          useBackdropShader: false,
                          showShadow: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.link_rounded,
                                size: 18,
                                color: c.primary,
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  'Auto-Pull Playlist',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: c.foreground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : OutlinedButton.icon(
                        onPressed: () async {
                          final id =
                              await showSpotifyImportSheet(context, ref);
                          if (id != null && id > 0) {
                            navCtrl.openLocalPlaylist(id);
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.foreground,
                          side: BorderSide(
                            color: c.primary.withValues(alpha: 0.6),
                          ),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                        icon: Icon(
                          Icons.link_rounded,
                          size: 18,
                          color: c.primary,
                        ),
                        label: const Text(
                          'Auto-Pull Playlist',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
              ),
            ],
          ),
          ),

          const SizedBox(height: 14),

          // Genre chips
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kHomeGenres.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final genre = kHomeGenres[idx];
                final selected = discovery.selectedGenre.id == genre.id;
                return GestureDetector(
                  onTap: () => discoveryCtrl.selectGenre(genre),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? c.primary : c.muted,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      genre.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? c.primaryForeground : c.foreground,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 22),

          // Signature SpotifyUIApp Playlist Section
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  _selectedTabIndex == 3
                      ? 'Downloaded'
                      : discovery.selectedGenre.id == 0
                          ? 'Playlist'
                          : 'Top ${discovery.selectedGenre.label}',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: c.foreground,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (activeHits.isNotEmpty && _selectedTabIndex != 3)
                GestureDetector(
                  onTap: () => widget.onPlayTracks(
                    activeHits.map((h) => h.toSong()).toList(),
                    shuffle: false,
                  ),
                  child: Text(
                    'Play all',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: c.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          if (_selectedTabIndex == 3)
            if (data.visibleLibrary.isEmpty)
              const EmptyState(
                icon: LucideIcons.download,
                variant: EmptyStateVariant.inline,
                title: 'No offline downloads yet',
                body: 'Tap ⋯ → Download on any track for offline playback.',
              )
            else
              for (final song in data.visibleLibrary)
                _SpotifyUiPlaylistRow(
                  song: song,
                  active: song.id == widget.activeTrackId,
                  liked: data.isLiked(song),
                  onPlay: () => widget.onPlaySong(song),
                  onToggleLike: () => dataCtrl.toggleLike(song),
                  onMore: () => showAddToPlaylistSheet(context, ref, song),
                )
          else if (discovery.loadingGenre && activeHits.isEmpty) ...[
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
                  final swipe = downloaded
                      ? SwipeLeftKind.like
                      : SwipeLeftKind.download;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: SongCard(
                      key: ValueKey(mapKey),
                      song: song,
                      downloadableDz: hit.dz,
                      liked: data.isLiked(song),
                      dl: dl.state,
                      dlProgress: dl.progress,
                      downloaded: downloaded,
                      active: song.id == widget.activeTrackId,
                      playing: widget.playing,
                      resolving: widget.resolvingDz != null &&
                          widget.resolvingDz == hit.dz,
                      swipeLeft: swipe,
                      onToggleLike: () => dataCtrl.toggleLike(song),
                      onDownload: () => dataCtrl.downloadSong(hit.dz, mapKey),
                      onSwipeLeft: () => swipe == SwipeLeftKind.like
                          ? dataCtrl.toggleLike(song)
                          : dataCtrl.downloadSong(hit.dz, mapKey),
                      onAddToQueue: () => widget.onAddToQueue(song),
                      onAddToPlaylist: () =>
                          showAddToPlaylistSheet(context, ref, song),
                      onPlay: () => widget.onPlayHit(hit),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }

  Widget _buildPortraitCarousel({
    required BuildContext context,
    required MusicDataState data,
    required HomeDiscoveryState discovery,
    required NavigationController navCtrl,
  }) {
    if (_selectedTabIndex == 1 && discovery.userPlaylists.isNotEmpty) {
      return SizedBox(
        height: 248,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: discovery.userPlaylists.length,
          separatorBuilder: (_, _) => const SizedBox(width: 16),
          itemBuilder: (context, i) {
            final pl = discovery.userPlaylists[i];
            return _PortraitCard(
              title: pl.name,
              subtitle:
                  '${pl.trackCount} ${pl.trackCount == 1 ? 'song' : 'songs'}',
              artwork: PlaylistMosaic(
                covers: pl.covers,
                size: 192,
                borderRadius: 18,
              ),
              onTap: () => navCtrl.openLocalPlaylist(pl.id),
            );
          },
        ),
      );
    }

    if (_selectedTabIndex == 2 && discovery.recentlyPlayed.isNotEmpty) {
      return SizedBox(
        height: 248,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: discovery.recentlyPlayed.length,
          separatorBuilder: (_, _) => const SizedBox(width: 16),
          itemBuilder: (context, i) {
            final song = discovery.recentlyPlayed[i];
            return _PortraitCard(
              title: song.title,
              subtitle: song.artist,
              artwork: SongArtwork(
                url: song.coverUrl,
                borderRadius: 18,
              ),
              onTap: () => widget.onPlaySong(song),
            );
          },
        ),
      );
    }

    if (_selectedTabIndex == 3 && data.visibleLibrary.isNotEmpty) {
      return SizedBox(
        height: 248,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: data.visibleLibrary.take(10).length,
          separatorBuilder: (_, _) => const SizedBox(width: 16),
          itemBuilder: (context, i) {
            final song = data.visibleLibrary[i];
            return _PortraitCard(
              title: song.title,
              subtitle: song.artist,
              artwork: SongArtwork(
                url: song.coverUrl,
                borderRadius: 18,
              ),
              onTap: () => widget.onPlaySong(song),
            );
          },
        ),
      );
    }

    // Default Trending tab: Featured Playlists + Recently Played
    final curated = discovery.featuredPlaylists;
    if (curated.isNotEmpty) {
      return SizedBox(
        height: 248,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: curated.length,
          separatorBuilder: (_, _) => const SizedBox(width: 16),
          itemBuilder: (context, i) {
            final pl = curated[i];
            return _PortraitCard(
              title: pl.title,
              subtitle: pl.creator,
              artwork: SongArtwork(
                url: pl.coverUrl,
                borderRadius: 18,
              ),
              onTap: () => navCtrl.openCuratedPlaylist(pl),
            );
          },
        ),
      );
    }

    return SizedBox(
      height: 248,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: discovery.recentlyPlayed.length,
        separatorBuilder: (_, _) => const SizedBox(width: 16),
        itemBuilder: (context, i) {
          final song = discovery.recentlyPlayed[i];
          return _PortraitCard(
            title: song.title,
            subtitle: song.artist,
            artwork: SongArtwork(
              url: song.coverUrl,
              borderRadius: 18,
            ),
            onTap: () => widget.onPlaySong(song),
          );
        },
      ),
    );
  }
}

/// Exact `SpotifyUIApp` portrait AlbumCard (`150dp` wide, `0.78` aspect ratio,
/// `18dp` corners, and crisp white `Icons.play_circle_filled_rounded` at bottom-right).
class _PortraitCard extends StatelessWidget {
  const _PortraitCard({
    required this.title,
    required this.subtitle,
    required this.artwork,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget artwork;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return BouncyTap(
      haptic: true,
      onTap: onTap,
      child: SizedBox(
        width: 150,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 0.78,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    artwork,
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.4),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.play_circle_filled_rounded,
                          size: 32,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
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
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                color: c.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Exact `SpotifyUIApp` Playlist row: circular 44dp play badge, title/artist,
/// right-aligned duration, and heart button.
class _SpotifyUiPlaylistRow extends StatelessWidget {
  const _SpotifyUiPlaylistRow({
    required this.song,
    required this.active,
    required this.liked,
    required this.onPlay,
    required this.onToggleLike,
    required this.onMore,
  });

  final Song song;
  final bool active;
  final bool liked;
  final VoidCallback onPlay;
  final VoidCallback onToggleLike;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onPlay,
      onLongPress: onMore,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.09),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.play_circle_filled_rounded,
                size: 26,
                color: active ? c.primary : Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: active ? c.primary : c.foreground,
                    ),
                  ),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: c.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              formatTime(song.duration),
              style: TextStyle(
                fontSize: 13,
                color: c.mutedForeground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            IconButton(
              onPressed: onToggleLike,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                size: 20,
                color: liked ? c.primary : c.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
