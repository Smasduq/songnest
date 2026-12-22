import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../app/toast_controller.dart';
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

/// Dedicated Album detail screen with blurred artwork backdrop, Play All,
/// Shuffle, Download Album, artist link, and full tracklist.
class AlbumDetailScreen extends ConsumerStatefulWidget {
  const AlbumDetailScreen({
    super.key,
    required this.album,
    required this.topInset,
    required this.bottomInset,
    required this.onPlayTracks,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
    this.resolvingDz,
  });

  final AlbumSummary album;
  final double topInset;
  final double bottomInset;
  final void Function(List<Song> tracks, {bool shuffle}) onPlayTracks;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;
  final int? resolvingDz;

  @override
  ConsumerState<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends ConsumerState<AlbumDetailScreen> {
  AlbumSummary? _fullAlbum;
  List<SearchHit> _tracks = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AlbumDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.album.id != widget.album.id) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail =
          await ref.read(deezerClientProvider).fetchAlbumDetail(widget.album.id);
      if (!mounted) return;
      setState(() {
        _fullAlbum = detail.album;
        _tracks = detail.tracks;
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

  void _downloadAlbum() {
    final data = ref.read(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    var queued = 0;
    for (final hit in _tracks) {
      final song = hit.toSong();
      if (!data.isDownloaded(song)) {
        queued++;
        unawaited(dataCtrl.downloadSong(hit.dz, 'alb-dz:${hit.dz}'));
      }
    }
    ref.read(toastProvider.notifier).show(
          queued == 0
              ? 'Album is already downloaded'
              : 'Queued $queued tracks for download',
        );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final album = _fullAlbum ?? widget.album;
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);

    if (_error != null && _tracks.isEmpty && !_loading) {
      return Padding(
        padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
        child: OfflineState(detail: _error, onRetry: _load),
      );
    }

    return Stack(
      children: [
        if (album.coverUrl.isNotEmpty)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 300,
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 38, sigmaY: 38),
                    child: Opacity(
                      opacity: 0.34,
                      child: SongArtworkImage(url: album.coverUrl),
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
                    url: album.coverUrl,
                    width: 168,
                    height: 168,
                    borderRadius: 24,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    album.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 4),
                  GestureDetector(
                    onTap: album.artistId != null
                        ? () => ref.read(navigationProvider.notifier).openArtist(
                              ArtistSummary(
                                id: album.artistId!,
                                name: album.artist,
                                pictureUrl: '',
                              ),
                            )
                        : null,
                    child: Text(
                      '${album.artist}${album.releaseDate.isNotEmpty ? ' · ${album.releaseDate.split('-').first}' : ''}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: album.artistId != null
                            ? c.primary
                            : c.mutedForeground,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      BouncyTap(
                        haptic: true,
                        onTap: _tracks.isEmpty
                            ? null
                            : () => widget.onPlayTracks(
                                  _tracks.map((h) => h.toSong()).toList(),
                                  shuffle: false,
                                ),
                        child: FilledButton.icon(
                          onPressed: _tracks.isEmpty
                              ? null
                              : () => widget.onPlayTracks(
                                    _tracks.map((h) => h.toSong()).toList(),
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
                            'Play album',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      BouncyTap(
                        haptic: true,
                        onTap: _tracks.isEmpty
                            ? null
                            : () => widget.onPlayTracks(
                                  _tracks.map((h) => h.toSong()).toList(),
                                  shuffle: true,
                                ),
                        child: OutlinedButton.icon(
                          onPressed: _tracks.isEmpty
                              ? null
                              : () => widget.onPlayTracks(
                                    _tracks.map((h) => h.toSong()).toList(),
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
                      if (_tracks.isNotEmpty)
                        IconButton.outlined(
                          onPressed: _downloadAlbum,
                          tooltip: 'Download album',
                          style: IconButton.styleFrom(
                            side: BorderSide(
                              color: c.border.withValues(alpha: 0.7),
                            ),
                          ),
                          icon: Icon(
                            LucideIcons.download,
                            size: 18,
                            color: c.foreground,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (_loading) ...[
                const SkeletonCard(),
                const SizedBox(height: 10),
                const SkeletonCard(),
              ] else
                for (final hit in _tracks)
                  Builder(
                    builder: (context) {
                      final song = hit.toSong();
                      final mapKey = 'alb-dz:${hit.dz}';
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
