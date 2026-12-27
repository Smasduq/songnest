import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_artwork.dart';
import '../../shared/widgets/song_card.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';

/// Dedicated Artist profile screen with blurred header, Play Top / Shuffle,
/// Albums horizontal shelf, and Top Tracks list.
class ArtistDetailScreen extends ConsumerStatefulWidget {
  const ArtistDetailScreen({
    super.key,
    required this.artist,
    required this.topInset,
    required this.bottomInset,
    required this.onPlayTracks,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
    this.resolvingDz,
  });

  final ArtistSummary artist;
  final double topInset;
  final double bottomInset;
  final void Function(List<Song> tracks, {bool shuffle}) onPlayTracks;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;
  final int? resolvingDz;

  @override
  ConsumerState<ArtistDetailScreen> createState() => _ArtistDetailScreenState();
}

class _ArtistDetailScreenState extends ConsumerState<ArtistDetailScreen> {
  ArtistSummary? _fullArtist;
  List<SearchHit> _topTracks = const [];
  List<AlbumSummary> _albums = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ArtistDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artist.id != widget.artist.id) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail =
          await ref.read(deezerClientProvider).fetchArtistDetail(widget.artist.id);
      if (!mounted) return;
      setState(() {
        _fullArtist = detail.artist;
        _topTracks = detail.topTracks;
        _albums = detail.albums;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyNetworkError(e);
      });
    }
  }

  String _formatFans(int fans) {
    if (fans >= 1000000) return '${(fans / 1000000).toStringAsFixed(1)}M fans';
    if (fans >= 1000) return '${(fans / 1000).toStringAsFixed(1)}K fans';
    return fans > 0 ? '$fans fans' : 'Artist';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final artist = _fullArtist ?? widget.artist;
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);
    final navCtrl = ref.read(navigationProvider.notifier);
    final followedArtists = ref.watch(followedArtistsProvider);
    final isFollowing = followedArtists.any(
      (a) =>
          (artist.id > 0 && a.id == artist.id) ||
          a.name.toLowerCase() == artist.name.toLowerCase(),
    );

    if (_error != null && _topTracks.isEmpty && !_loading) {
      return Padding(
        padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
        child: OfflineState(detail: _error, onRetry: _load),
      );
    }

    return RefreshIndicator(
      edgeOffset: widget.topInset + 56,
      color: c.primary,
      backgroundColor: c.card,
      onRefresh: _load,
      child: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 290,
            backgroundColor: c.background,
            surfaceTintColor: Colors.transparent,
            leading: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Center(
                child: LiquidGlassIconButton(
                  onPressed: navCtrl.back,
                  tooltip: 'Back',
                  icon: Icons.arrow_back_rounded,
                  iconSize: 21,
                  iconColor: c.foreground,
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Center(
                  child: LiquidGlassIconButton(
                    onPressed: navCtrl.openSettings,
                    tooltip: 'Settings',
                    icon: Icons.settings_rounded,
                    iconSize: 20,
                    iconColor: c.foreground,
                  ),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.parallax,
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (artist.pictureUrl.isNotEmpty)
                    SongArtworkImage(
                      url: artist.pictureUrl,
                      fit: BoxFit.cover,
                    )
                  else
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            c.primary.withValues(alpha: 0.65),
                            c.card,
                          ],
                        ),
                      ),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.20),
                          Colors.black.withValues(alpha: 0.45),
                          c.background,
                        ],
                        stops: const [0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 14,
                    child: Text(
                      artist.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.0,
                        height: 1.05,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, 6, 14, widget.bottomInset),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _formatFans(artist.fans),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: c.mutedForeground,
                        ),
                      ),
                    ),
                    BouncyTap(
                      haptic: true,
                      onTap: () => ref
                          .read(followedArtistsProvider.notifier)
                          .toggleFollow(artist),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: isFollowing
                              ? c.primary.withValues(alpha: 0.18)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isFollowing
                                ? c.primary
                                : c.foreground.withValues(alpha: 0.45),
                            width: 1.4,
                          ),
                        ),
                        child: Text(
                          isFollowing ? 'Following' : 'Follow',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: isFollowing ? c.primary : c.foreground,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    BouncyTap(
                      haptic: true,
                      onTap: _topTracks.isEmpty
                          ? null
                          : () => widget.onPlayTracks(
                                _topTracks.map((h) => h.toSong()).toList(),
                                shuffle: true,
                              ),
                      child: IconButton(
                        onPressed: _topTracks.isEmpty
                            ? null
                            : () => widget.onPlayTracks(
                                  _topTracks.map((h) => h.toSong()).toList(),
                                  shuffle: true,
                                ),
                        tooltip: 'Shuffle artist',
                        icon: Icon(
                          Icons.shuffle_rounded,
                          size: 26,
                          color: c.mutedForeground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    BouncyTap(
                      haptic: true,
                      onTap: _topTracks.isEmpty
                          ? null
                          : () => widget.onPlayTracks(
                                _topTracks.map((h) => h.toSong()).toList(),
                                shuffle: false,
                              ),
                      child: SizedBox(
                        width: 54,
                        height: 54,
                        child: FilledButton(
                          onPressed: _topTracks.isEmpty
                              ? null
                              : () => widget.onPlayTracks(
                                    _topTracks.map((h) => h.toSong()).toList(),
                                    shuffle: false,
                                  ),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.primary,
                            foregroundColor: c.primaryForeground,
                            shape: const CircleBorder(),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            size: 32,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

              if (_albums.isNotEmpty) ...[
                const SizedBox(height: 22),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'ALBUMS',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2.2,
                      color: c.mutedForeground,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 176,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _albums.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (ctx, i) {
                      final alb = _albums[i];
                      return BouncyTap(
                        haptic: true,
                        onTap: () => navCtrl.openAlbum(alb),
                        child: SizedBox(
                          width: 128,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SongArtwork(
                                url: alb.coverUrl,
                                width: 128,
                                height: 128,
                                borderRadius: 18,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                alb.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: c.foreground,
                                ),
                              ),
                              Text(
                                alb.releaseDate.isNotEmpty
                                    ? alb.releaseDate.split('-').first
                                    : 'Album',
                                maxLines: 1,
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

              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'POPULAR TRACKS',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.2,
                    color: c.mutedForeground,
                  ),
                ),
              ),
              const SizedBox(height: 8),

              if (_loading) ...[
                const SkeletonCard(),
                const SizedBox(height: 10),
                const SkeletonCard(),
              ] else
                for (final hit in _topTracks)
                  Builder(
                    builder: (context) {
                      final song = hit.toSong();
                      final mapKey = 'art-dz:${hit.dz}';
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
                          onPlay: () => widget.onPlaySong(song),
                        ),
                      );
                    },
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
