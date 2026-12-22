import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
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

    if (_error != null && _topTracks.isEmpty && !_loading) {
      return Padding(
        padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
        child: OfflineState(detail: _error, onRetry: _load),
      );
    }

    return Stack(
      children: [
        if (artist.pictureUrl.isNotEmpty)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 290,
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 36, sigmaY: 36),
                    child: Opacity(
                      opacity: 0.32,
                      child: SongArtworkImage(url: artist.pictureUrl),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          c.background.withValues(alpha: 0.2),
                          c.background,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        RefreshIndicator(
          edgeOffset: widget.topInset,
          onRefresh: _load,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              14,
              widget.topInset,
              14,
              widget.bottomInset,
            ),
            children: [
              Column(
                children: [
                  SongArtwork(
                    url: artist.pictureUrl,
                    width: 148,
                    height: 148,
                    borderRadius: 74,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    artist.name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatFans(artist.fans),
                    style: TextStyle(fontSize: 13, color: c.mutedForeground),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      BouncyTap(
                        haptic: true,
                        onTap: _topTracks.isEmpty
                            ? null
                            : () => widget.onPlayTracks(
                                  _topTracks.map((h) => h.toSong()).toList(),
                                  shuffle: false,
                                ),
                        child: FilledButton.icon(
                          onPressed: _topTracks.isEmpty
                              ? null
                              : () => widget.onPlayTracks(
                                    _topTracks.map((h) => h.toSong()).toList(),
                                    shuffle: false,
                                  ),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.primary,
                            foregroundColor: c.primaryForeground,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 11,
                            ),
                          ),
                          icon: const Icon(LucideIcons.play, size: 16),
                          label: const Text(
                            'Play top',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      BouncyTap(
                        haptic: true,
                        onTap: _topTracks.isEmpty
                            ? null
                            : () => widget.onPlayTracks(
                                  _topTracks.map((h) => h.toSong()).toList(),
                                  shuffle: true,
                                ),
                        child: OutlinedButton.icon(
                          onPressed: _topTracks.isEmpty
                              ? null
                              : () => widget.onPlayTracks(
                                    _topTracks.map((h) => h.toSong()).toList(),
                                    shuffle: true,
                                  ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.foreground,
                            side: BorderSide(
                              color: c.border.withValues(alpha: 0.7),
                            ),
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(LucideIcons.shuffle, size: 15),
                          label: const Text('Shuffle'),
                        ),
                      ),
                    ],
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
            ],
          ),
        ),
      ],
    );
  }
}
