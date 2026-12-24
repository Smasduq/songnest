import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/api/music_api_client.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/playlist_mosaic.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_artwork.dart';
import '../../shared/widgets/song_card.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import 'add_to_playlist_sheet.dart';
import 'playlists_controller.dart';

/// Detail page for both Custom Offline Playlists (`localPlaylistId`) and
/// Curated Deezer Playlists (`curatedPlaylist`).
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({
    super.key,
    this.localPlaylistId,
    this.curatedPlaylist,
    required this.topInset,
    required this.bottomInset,
    required this.onPlayTracks,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
    this.resolvingDz,
  });

  final int? localPlaylistId;
  final CuratedPlaylist? curatedPlaylist;
  final double topInset;
  final double bottomInset;
  final void Function(List<Song> tracks, {bool shuffle}) onPlayTracks;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;
  final int? resolvingDz;

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  List<Song> _tracks = const [];
  bool _loading = true;
  String? _error;
  bool _savingCurated = false;

  @override
  void initState() {
    super.initState();
    _loadTracks();
  }

  @override
  void didUpdateWidget(covariant PlaylistDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.localPlaylistId != widget.localPlaylistId ||
        oldWidget.curatedPlaylist?.id != widget.curatedPlaylist?.id) {
      _loadTracks();
    }
  }

  Future<void> _loadTracks() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (widget.localPlaylistId != null) {
        final library = ref.read(musicDataProvider).library;
        final tracks = await ref.read(localDbProvider).getPlaylistTracks(
              widget.localPlaylistId!,
              library: library,
            );
        if (!mounted) return;
        setState(() {
          _tracks = tracks;
          _loading = false;
        });
      } else if (widget.curatedPlaylist != null) {
        final hits = await ref
            .read(deezerClientProvider)
            .fetchPlaylistTracks(widget.curatedPlaylist!.id);
        if (!mounted) return;
        setState(() {
          _tracks = hits.map((h) => h.toSong()).toList();
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyNetworkError(e);
      });
    }
  }

  String _trackMapKey(
    Song song, {
    UserPlaylist? localPl,
    CuratedPlaylist? curated,
  }) =>
      localPl != null
          ? 'pl-${localPl.id}-${song.id}'
          : 'cpl-${curated?.id ?? 0}-${song.id}';

  Future<void> _downloadAll({
    UserPlaylist? localPl,
    CuratedPlaylist? curated,
  }) async {
    final data = ref.read(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    var queued = 0;
    for (final song in _tracks) {
      final dz = song.deezerId ?? dzOf(song);
      if (dz != null && !data.isDownloaded(song)) {
        queued++;
        final mapKey = _trackMapKey(song, localPl: localPl, curated: curated);
        unawaited(dataCtrl.downloadSong(dz, mapKey));
      }
    }
    if (queued == 0) {
      ref.read(toastProvider.notifier).show('All tracks are already downloaded');
    } else {
      ref.read(toastProvider.notifier).show('Queued $queued tracks for download');
    }
  }

  Future<void> _renameLocal(UserPlaylist pl) async {
    final ctrl = TextEditingController(text: pl.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        return AlertDialog(
          backgroundColor: c.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Rename playlist', style: TextStyle(color: c.foreground)),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            style: TextStyle(color: c.foreground),
            decoration: const InputDecoration(
              hintText: 'Playlist name',
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: TextStyle(color: c.mutedForeground)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              style: FilledButton.styleFrom(
                backgroundColor: c.primary,
                foregroundColor: c.primaryForeground,
                shape: const StadiumBorder(),
              ),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    ctrl.dispose();
    if (nextName != null && nextName.isNotEmpty) {
      await ref.read(playlistsProvider.notifier).renamePlaylist(pl.id, nextName);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);
    final userPlaylists = ref.watch(playlistsProvider).userPlaylists;

    final localPl = widget.localPlaylistId != null
        ? userPlaylists.cast<UserPlaylist?>().firstWhere(
              (p) => p?.id == widget.localPlaylistId,
              orElse: () => null,
            )
        : null;
    final curated = widget.curatedPlaylist;

    final title = localPl?.name ?? curated?.title ?? 'Playlist';
    final subtitle = localPl != null
        ? '${_tracks.length} ${_tracks.length == 1 ? 'song' : 'songs'} · Offline playlist'
        : '${curated?.creator ?? 'Curated'} · ${_tracks.isNotEmpty ? _tracks.length : (curated?.trackCount ?? 0)} songs';
    final heroCover = localPl != null
        ? (localPl.covers.isNotEmpty ? localPl.covers.first : '')
        : (curated?.coverUrl ?? '');

    // Compute live playlist-wide download progress across all tracks
    var downloadableCount = 0;
    var downloadedCount = 0;
    var activeCount = 0;
    var queuedCount = 0;
    var activeProgressSum = 0.0;
    for (final song in _tracks) {
      final dz = song.deezerId ?? dzOf(song);
      final isDone = data.isDownloaded(song);
      if (dz == null && !isDone) continue;
      downloadableCount++;
      if (isDone) {
        downloadedCount++;
        continue;
      }
      final mapKey = _trackMapKey(song, localPl: localPl, curated: curated);
      final dl = dlMap[mapKey];
      if (dl != null) {
        if (dl.state == DlState.working) {
          activeCount++;
          activeProgressSum += (dl.progress / 100.0).clamp(0.0, 1.0);
        } else if (dl.state == DlState.queued) {
          queuedCount++;
        }
      }
    }
    final isDownloadingPlaylist = activeCount > 0 || queuedCount > 0;
    final allDownloaded =
        downloadableCount > 0 && downloadedCount == downloadableCount;
    final playlistProgress = downloadableCount > 0
        ? ((downloadedCount + activeProgressSum) / downloadableCount)
            .clamp(0.0, 1.0)
        : 0.0;

    if (_error != null && _tracks.isEmpty && !_loading) {
      return Padding(
        padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
        child: OfflineState(detail: _error, onRetry: _loadTracks),
      );
    }

    return Stack(
      children: [
        if (heroCover.isNotEmpty)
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
                      opacity: 0.32,
                      child: SongArtworkImage(url: heroCover),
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
          onRefresh: _loadTracks,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              14,
              widget.topInset,
              14,
              widget.bottomInset,
            ),
            children: [
              // Hero header
              Column(
                children: [
                  if (localPl != null)
                    PlaylistMosaic(
                      covers: localPl.covers,
                      size: 164,
                      borderRadius: 24,
                    )
                  else
                    SongArtwork(
                      url: heroCover,
                      width: 164,
                      height: 164,
                      borderRadius: 24,
                    ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: c.mutedForeground),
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
                            : () => widget.onPlayTracks(_tracks, shuffle: false),
                        child: FilledButton.icon(
                          onPressed: _tracks.isEmpty
                              ? null
                              : () =>
                                  widget.onPlayTracks(_tracks, shuffle: false),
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
                            'Play all',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      BouncyTap(
                        haptic: true,
                        onTap: _tracks.isEmpty
                            ? null
                            : () => widget.onPlayTracks(_tracks, shuffle: true),
                        child: OutlinedButton.icon(
                          onPressed: _tracks.isEmpty
                              ? null
                              : () =>
                                  widget.onPlayTracks(_tracks, shuffle: true),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.foreground,
                            side: BorderSide(
                              color: c.border.withValues(alpha: 0.7),
                            ),
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                          ),
                          icon: const Icon(LucideIcons.shuffle, size: 15),
                          label: const Text('Shuffle'),
                        ),
                      ),
                      if (_tracks.isNotEmpty)
                        IconButton.outlined(
                          onPressed: () =>
                              _downloadAll(localPl: localPl, curated: curated),
                          tooltip: allDownloaded
                              ? 'All tracks downloaded'
                              : 'Download all',
                          style: IconButton.styleFrom(
                            side: BorderSide(
                              color: allDownloaded
                                  ? c.primary.withValues(alpha: 0.7)
                                  : c.border.withValues(alpha: 0.7),
                            ),
                          ),
                          icon: Icon(
                            allDownloaded
                                ? LucideIcons.circleCheck
                                : LucideIcons.download,
                            size: 18,
                            color: allDownloaded ? c.primary : c.foreground,
                          ),
                        ),
                      if (curated != null && _tracks.isNotEmpty)
                        IconButton.outlined(
                          onPressed: _savingCurated
                              ? null
                              : () async {
                                  setState(() => _savingCurated = true);
                                  await ref
                                      .read(playlistsProvider.notifier)
                                      .saveCuratedPlaylist(curated, _tracks);
                                  if (mounted) {
                                    setState(() => _savingCurated = false);
                                  }
                                },
                          tooltip: 'Save to Your Playlists',
                          style: IconButton.styleFrom(
                            side: BorderSide(
                              color: c.border.withValues(alpha: 0.7),
                            ),
                          ),
                          icon: Icon(
                            LucideIcons.bookmarkPlus,
                            size: 18,
                            color: c.primary,
                          ),
                        ),
                      if (localPl != null) ...[
                        IconButton.outlined(
                          onPressed: () => _renameLocal(localPl),
                          tooltip: 'Rename playlist',
                          style: IconButton.styleFrom(
                            side: BorderSide(
                              color: c.border.withValues(alpha: 0.7),
                            ),
                          ),
                          icon: Icon(
                            LucideIcons.pencil,
                            size: 17,
                            color: c.foreground,
                          ),
                        ),
                        IconButton.outlined(
                          onPressed: () async {
                            await ref
                                .read(playlistsProvider.notifier)
                                .deletePlaylist(localPl.id, localPl.name);
                            if (mounted) {
                              ref.read(navigationProvider.notifier).back();
                            }
                          },
                          tooltip: 'Delete playlist',
                          style: IconButton.styleFrom(
                            side: BorderSide(
                              color: c.destructive.withValues(alpha: 0.6),
                            ),
                          ),
                          icon: Icon(
                            LucideIcons.trash2,
                            size: 17,
                            color: c.destructive,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              if (isDownloadingPlaylist) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.card.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: c.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            LucideIcons.download,
                            size: 15,
                            color: c.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Downloading playlist · $downloadedCount / $downloadableCount tracks',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: c.foreground,
                              ),
                            ),
                          ),
                          Text(
                            '${(playlistProgress * 100).round()}%',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: c.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: playlistProgress,
                          minHeight: 6,
                          backgroundColor: c.subtleFill,
                          color: c.primary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (activeCount > 0) '$activeCount downloading',
                          if (queuedCount > 0) '$queuedCount queued',
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: c.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (_loading) ...[
                const SkeletonCard(),
                const SizedBox(height: 10),
                const SkeletonCard(),
                const SizedBox(height: 10),
                const SkeletonCard(),
              ] else if (_tracks.isEmpty)
                const EmptyState(
                  icon: LucideIcons.listMusic,
                  variant: EmptyStateVariant.inline,
                  title: 'This playlist is empty',
                  body: 'Tap ⋯ → Add to playlist on any song to build it up.',
                )
              else if (localPl != null)
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _tracks.length,
                  onReorderItem: (oldIndex, newIndex) async {
                    final next = [..._tracks];
                    final item = next.removeAt(oldIndex);
                    next.insert(newIndex, item);
                    setState(() => _tracks = next);
                    await ref
                        .read(playlistsProvider.notifier)
                        .reorderPlaylist(
                          localPl.id,
                          next.map((s) => s.id).toList(),
                        );
                  },
                  itemBuilder: (context, idx) {
                    final song = _tracks[idx];
                    final dz = song.deezerId ?? dzOf(song);
                    final mapKey = 'pl-${localPl.id}-${song.id}';
                    final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;
                    final downloaded = data.isDownloaded(song);
                    return Padding(
                      key: ValueKey(mapKey),
                      padding: const EdgeInsets.only(bottom: 6),
                      child: SongCard(
                        song: song,
                        downloadableDz: dz,
                        liked: data.isLiked(song),
                        dl: dl.state,
                        dlProgress: dl.progress,
                        downloaded: downloaded,
                        active: song.id == widget.activeTrackId,
                        playing: widget.playing,
                        resolving:
                            widget.resolvingDz != null && widget.resolvingDz == dz,
                        swipeLeft: SwipeLeftKind.delete,
                        onToggleLike: () => dataCtrl.toggleLike(song),
                        onDownload: () {
                          if (dz != null) dataCtrl.downloadSong(dz, mapKey);
                        },
                        onDelete: () async {
                          await ref
                              .read(playlistsProvider.notifier)
                              .removeSongFromPlaylist(localPl.id, song.id);
                          setState(() {
                            _tracks = _tracks
                                .where((t) => t.id != song.id)
                                .toList();
                          });
                        },
                        onSwipeLeft: () async {
                          await ref
                              .read(playlistsProvider.notifier)
                              .removeSongFromPlaylist(localPl.id, song.id);
                          setState(() {
                            _tracks = _tracks
                                .where((t) => t.id != song.id)
                                .toList();
                          });
                        },
                        onAddToQueue: () => widget.onAddToQueue(song),
                        onAddToPlaylist: () =>
                            showAddToPlaylistSheet(context, ref, song),
                        onPlay: () => widget.onPlaySong(song),
                      ),
                    );
                  },
                )
              else
                for (var i = 0; i < _tracks.length; i++)
                  Builder(
                    builder: (context) {
                      final song = _tracks[i];
                      final dz = song.deezerId ?? dzOf(song);
                      final mapKey = 'cpl-${curated?.id ?? 0}-${song.id}';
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
                          downloadableDz: dz,
                          liked: data.isLiked(song),
                          dl: dl.state,
                          dlProgress: dl.progress,
                          downloaded: downloaded,
                          active: song.id == widget.activeTrackId,
                          playing: widget.playing,
                          resolving: widget.resolvingDz != null &&
                              widget.resolvingDz == dz,
                          swipeLeft: swipe,
                          onToggleLike: () => dataCtrl.toggleLike(song),
                          onDownload: () {
                            if (dz != null) dataCtrl.downloadSong(dz, mapKey);
                          },
                          onSwipeLeft: () {
                            if (swipe == SwipeLeftKind.like) {
                              dataCtrl.toggleLike(song);
                            } else if (dz != null) {
                              dataCtrl.downloadSong(dz, mapKey);
                            }
                          },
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
