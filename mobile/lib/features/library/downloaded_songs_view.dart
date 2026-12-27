import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/playlist_mosaic.dart';
import '../../shared/widgets/song_card.dart';
import '../playlists/add_to_playlist_sheet.dart';
import 'download_queue_controller.dart';
import 'library_bento_grid.dart';
import 'music_data_controller.dart';

/// A grouped bucket of downloaded tracks (by Artist or Album).
@immutable
class SongGroupBucket {
  const SongGroupBucket({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.songs,
    required this.covers,
  });

  final String key;
  final String title;
  final String subtitle;
  final List<Song> songs;
  final List<String> covers;
}

/// Groups [songs] by artist name, sorted by track count desc then alphabetically.
List<SongGroupBucket> groupSongsByArtist(List<Song> songs) {
  final map = <String, List<Song>>{};
  for (final s in songs) {
    final artist = s.artist.trim().isEmpty ? 'Unknown Artist' : s.artist.trim();
    map.putIfAbsent(artist, () => []).add(s);
  }
  final buckets = map.entries.map((e) {
    final covers = e.value
        .map((s) => s.coverUrl)
        .where((u) => u.trim().isNotEmpty)
        .toSet()
        .take(4)
        .toList();
    final count = e.value.length;
    return SongGroupBucket(
      key: 'artist:${e.key.toLowerCase()}',
      title: e.key,
      subtitle: '$count ${count == 1 ? 'song' : 'songs'}',
      songs: e.value,
      covers: covers,
    );
  }).toList();

  buckets.sort((a, b) {
    final byCount = b.songs.length.compareTo(a.songs.length);
    if (byCount != 0) return byCount;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return buckets;
}

/// Groups [songs] by album title, sorted by track count desc then alphabetically.
List<SongGroupBucket> groupSongsByAlbum(List<Song> songs) {
  final map = <String, List<Song>>{};
  for (final s in songs) {
    final album = s.album.trim().isEmpty ? 'Singles' : s.album.trim();
    map.putIfAbsent(album, () => []).add(s);
  }
  final buckets = map.entries.map((e) {
    final firstArtist = e.value.first.artist.trim();
    final covers = e.value
        .map((s) => s.coverUrl)
        .where((u) => u.trim().isNotEmpty)
        .toSet()
        .take(4)
        .toList();
    final count = e.value.length;
    return SongGroupBucket(
      key: 'album:${e.key.toLowerCase()}',
      title: e.key,
      subtitle: firstArtist.isNotEmpty
          ? '$firstArtist · $count ${count == 1 ? 'song' : 'songs'}'
          : '$count ${count == 1 ? 'song' : 'songs'}',
      songs: e.value,
      covers: covers,
    );
  }).toList();

  buckets.sort((a, b) {
    final byCount = b.songs.length.compareTo(a.songs.length);
    if (byCount != 0) return byCount;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return buckets;
}

/// Returns the first-character A–Z / `#` bucket for a song label.
String initialBucketFor(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return '#';
  final ch = trimmed[0].toUpperCase();
  if (ch.codeUnitAt(0) >= 65 && ch.codeUnitAt(0) <= 90) return ch;
  return '#';
}

/// Returns the sorted set of unique A–Z / `#` initials present in [songs].
List<String> availableInitialLetters(List<Song> songs, LibrarySort sort) {
  final set = <String>{};
  for (final s in songs) {
    final label = sort == LibrarySort.artist ? s.artist : s.title;
    set.add(initialBucketFor(label));
  }
  final list = set.toList()
    ..sort((a, b) {
      if (a == '#') return 1;
      if (b == '#') return -1;
      return a.compareTo(b);
    });
  return list;
}

/// Organized, virtualized Downloaded Songs hub designed for 1,000+ offline tracks:
/// - Instant inline search/filter by title, artist, or album
/// - Play All & Shuffle quick controls with total track count & duration
/// - Group By switcher: Songs (with A–Z quick-filter bar), Artists, Albums
/// - Virtualized `SliverList.builder` so 1,000+ songs scroll at 60/120fps
class DownloadedSongsSliverHub extends ConsumerStatefulWidget {
  const DownloadedSongsSliverHub({
    super.key,
    required this.songs,
    required this.sort,
    required this.gridMode,
    required this.groupBy,
    required this.onGroupByChanged,
    required this.onPlaySong,
    required this.onPlayTracks,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
  });

  final List<Song> songs;
  final LibrarySort sort;
  final bool gridMode;
  final DownloadsGroupBy groupBy;
  final ValueChanged<DownloadsGroupBy> onGroupByChanged;
  final void Function(Song song) onPlaySong;
  final void Function(List<Song> tracks, {bool shuffle})? onPlayTracks;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;

  @override
  ConsumerState<DownloadedSongsSliverHub> createState() =>
      _DownloadedSongsSliverHubState();
}

class _DownloadedSongsSliverHubState
    extends ConsumerState<DownloadedSongsSliverHub> {
  final TextEditingController _filterCtrl = TextEditingController();
  String _query = '';
  String? _selectedLetter;
  String? _activeGroupKey;

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  String _formatTotalDuration(List<Song> list) {
    final totalSecs = list.fold<int>(0, (acc, s) => acc + s.duration);
    if (totalSecs <= 0) return '';
    final hours = totalSecs ~/ 3600;
    final mins = (totalSecs % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${mins}m';
    return '${mins}m';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final data = ref.watch(musicDataProvider);
    final ctrl = ref.read(musicDataProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);

    if (widget.songs.isEmpty) {
      return const SliverToBoxAdapter(
        child: EmptyState(
          icon: LucideIcons.download,
          variant: EmptyStateVariant.inline,
          title: 'No downloads yet',
          body:
              'Pick any song on Home or Search, then tap ⋯ → Download to keep it offline.',
        ),
      );
    }

    // Apply instant text query filter first.
    final q = _query.trim().toLowerCase();
    final queryFiltered = q.isEmpty
        ? widget.songs
        : widget.songs.where((s) {
            return s.title.toLowerCase().contains(q) ||
                s.artist.toLowerCase().contains(q) ||
                s.album.toLowerCase().contains(q);
          }).toList();

    final letters = availableInitialLetters(queryFiltered, widget.sort);
    final effectiveLetter =
        _selectedLetter != null && letters.contains(_selectedLetter)
            ? _selectedLetter
            : null;

    // Group buckets when in Artists or Albums mode.
    final buckets = switch (widget.groupBy) {
      DownloadsGroupBy.artists => groupSongsByArtist(queryFiltered),
      DownloadsGroupBy.albums => groupSongsByAlbum(queryFiltered),
      DownloadsGroupBy.songs => const <SongGroupBucket>[],
    };

    SongGroupBucket? drilledBucket;
    if (_activeGroupKey != null && widget.groupBy != DownloadsGroupBy.songs) {
      for (final b in buckets) {
        if (b.key == _activeGroupKey) {
          drilledBucket = b;
          break;
        }
      }
    }

    final displaySongs = drilledBucket != null
        ? drilledBucket.songs
        : (effectiveLetter == null
            ? queryFiltered
            : queryFiltered.where((s) {
                final label =
                    widget.sort == LibrarySort.artist ? s.artist : s.title;
                return initialBucketFor(label) == effectiveLetter;
              }).toList());

    final durationText = _formatTotalDuration(displaySongs);
    final summaryLine = durationText.isEmpty
        ? '${displaySongs.length} ${displaySongs.length == 1 ? 'song' : 'songs'}'
        : '${displaySongs.length} ${displaySongs.length == 1 ? 'song' : 'songs'} · $durationText';

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Inline search box for instant filtering across 1,000+ downloads
              _DownloadsSearchField(
                controller: _filterCtrl,
                query: _query,
                hint: 'Filter ${widget.songs.length} downloaded songs…',
                onChanged: (v) => setState(() {
                  _query = v;
                  _selectedLetter = null;
                }),
                onClear: () {
                  _filterCtrl.clear();
                  setState(() {
                    _query = '';
                    _selectedLetter = null;
                  });
                },
              ),
              const SizedBox(height: 10),

              // Group-by pills (Songs / Artists / Albums) + Play / Shuffle controls
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final g in DownloadsGroupBy.values)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: BouncyTap(
                                haptic: true,
                                onTap: () {
                                  setState(() {
                                    _activeGroupKey = null;
                                    _selectedLetter = null;
                                  });
                                  widget.onGroupByChanged(g);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: widget.groupBy == g
                                        ? c.primary.withValues(alpha: 0.20)
                                        : c.muted,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: widget.groupBy == g
                                          ? c.primary
                                          : Colors.transparent,
                                      width: 1.2,
                                    ),
                                  ),
                                  child: Text(
                                    g.label,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: widget.groupBy == g
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: widget.groupBy == g
                                          ? c.primary
                                          : c.foreground,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (displaySongs.isNotEmpty &&
                      widget.onPlayTracks != null) ...[
                    const SizedBox(width: 6),
                    BouncyTap(
                      haptic: true,
                      onTap: () =>
                          widget.onPlayTracks!(displaySongs, shuffle: true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: c.muted,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Icon(
                          Icons.shuffle_rounded,
                          size: 17,
                          color: c.foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    BouncyTap(
                      haptic: true,
                      onTap: () =>
                          widget.onPlayTracks!(displaySongs, shuffle: false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: c.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_arrow_rounded,
                              size: 17,
                              color: c.primaryForeground,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'Play',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: c.primaryForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              const SizedBox(height: 8),

              // Summary line + optional drill-down back chip
              Row(
                children: [
                  if (drilledBucket != null) ...[
                    BouncyTap(
                      haptic: true,
                      onTap: () => setState(() => _activeGroupKey = null),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: c.muted,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_back_rounded,
                              size: 14,
                              color: c.foreground,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'All ${widget.groupBy.label}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: c.foreground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${drilledBucket.title} · $summaryLine',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: c.foreground,
                        ),
                      ),
                    ),
                  ] else
                    Text(
                      widget.groupBy == DownloadsGroupBy.songs
                          ? summaryLine
                          : '${buckets.length} ${widget.groupBy.label.toLowerCase()} · $summaryLine',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.mutedForeground,
                      ),
                    ),
                ],
              ),

              // A-Z quick-jump strip in Songs view when there are many songs
              if (widget.groupBy == DownloadsGroupBy.songs &&
                  letters.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 28,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _AlphaChip(
                        label: 'All',
                        selected: effectiveLetter == null,
                        onTap: () => setState(() => _selectedLetter = null),
                      ),
                      for (final letter in letters)
                        _AlphaChip(
                          label: letter,
                          selected: effectiveLetter == letter,
                          onTap: () => setState(
                            () => _selectedLetter =
                                effectiveLetter == letter ? null : letter,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
            ],
          ),
        ),

        // Grouped Artists / Albums view (Bento Grid when gridMode is on, else clean list)
        if (widget.groupBy != DownloadsGroupBy.songs &&
            drilledBucket == null) ...[
          if (buckets.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                icon: LucideIcons.search,
                variant: EmptyStateVariant.inline,
                title: 'No matching downloads',
                body: 'Try a different song, artist, or album filter.',
              ),
            )
          else if (widget.gridMode)
            SliverToBoxAdapter(
              child: LibraryBentoGrid(
                items: [
                  for (final bucket in buckets)
                    LibraryBentoItem(
                      id: bucket.key,
                      title: bucket.title,
                      subtitle: bucket.subtitle,
                      songCount: bucket.songs.length,
                      badge: widget.groupBy == DownloadsGroupBy.artists
                          ? 'Artist'
                          : 'Album',
                      artwork: LayoutBuilder(
                        builder: (_, box) => PlaylistMosaic(
                          covers: bucket.covers,
                          size: box.maxWidth,
                          borderRadius: 12,
                        ),
                      ),
                      onTap: () =>
                          setState(() => _activeGroupKey = bucket.key),
                      onQuickPlay: widget.onPlayTracks == null
                          ? null
                          : () => widget.onPlayTracks!(
                                bucket.songs,
                                shuffle: false,
                              ),
                    ),
                ],
              ),
            )
          else
            SliverList.builder(
              itemCount: buckets.length,
              itemBuilder: (context, index) {
                final bucket = buckets[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _GroupBucketRow(
                    bucket: bucket,
                    onTap: () => setState(() => _activeGroupKey = bucket.key),
                    onPlay: widget.onPlayTracks == null
                        ? null
                        : () => widget.onPlayTracks!(
                              bucket.songs,
                              shuffle: false,
                            ),
                  ),
                );
              },
            ),
        ] else if (displaySongs.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyState(
              icon: LucideIcons.search,
              variant: EmptyStateVariant.inline,
              title: 'No matching downloads',
              body: 'Try clearing your filter or switching letters.',
            ),
          )
        else
          // Virtualized song list — smoothly handles 1,000+ downloaded tracks!
          SliverList.builder(
            itemCount: displaySongs.length,
            itemBuilder: (context, index) {
              final song = displaySongs[index];
              final mapKey = 'lib-${song.id}';
              final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: SongCard(
                  key: ValueKey(mapKey),
                  song: song,
                  downloadableDz: null,
                  liked: data.isLiked(song),
                  dl: dl.state,
                  dlProgress: dl.progress,
                  downloaded: true,
                  active: song.id == widget.activeTrackId,
                  playing: widget.playing,
                  swipeLeft: SwipeLeftKind.delete,
                  onToggleLike: () => ctrl.toggleLike(song),
                  onDownload: () {},
                  onDelete: () => ctrl.deleteSong(song),
                  onSwipeLeft: () => ctrl.deleteSong(song),
                  onAddToQueue: () => widget.onAddToQueue(song),
                  onAddToPlaylist: () =>
                      showAddToPlaylistSheet(context, ref, song),
                  onPlay: () => widget.onPlaySong(song),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _DownloadsSearchField extends StatelessWidget {
  const _DownloadsSearchField({
    required this.controller,
    required this.query,
    required this.hint,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String query;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = Row(
      children: [
        Icon(Icons.search_rounded, size: 19, color: c.mutedForeground),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: c.foreground,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                fontSize: 13,
                color: c.mutedForeground.withValues(alpha: 0.8),
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
        if (query.isNotEmpty)
          IconButton(
            onPressed: onClear,
            tooltip: 'Clear filter',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 18, color: c.mutedForeground),
          ),
      ],
    );

    if (context.isLiquidGlass) {
      return LiquidGlassSurface(
        borderRadius: BorderRadius.circular(16),
        useBackdropShader: false,
        showShadow: false,
        padding: const EdgeInsets.only(left: 12, right: 4),
        child: row,
      );
    }

    return Container(
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border.withValues(alpha: 0.5)),
      ),
      child: row,
    );
  }
}

class _AlphaChip extends StatelessWidget {
  const _AlphaChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.primary : c.muted,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: selected ? c.primaryForeground : c.foreground,
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupBucketRow extends StatelessWidget {
  const _GroupBucketRow({
    required this.bucket,
    required this.onTap,
    this.onPlay,
  });

  final SongGroupBucket bucket;
  final VoidCallback onTap;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: c.subtleFill,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            PlaylistMosaic(
              covers: bucket.covers,
              size: 54,
              borderRadius: 10,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bucket.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    bucket.subtitle,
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
            if (onPlay != null)
              IconButton(
                onPressed: onPlay,
                tooltip: 'Play ${bucket.title}',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.play_circle_filled_rounded,
                  size: 28,
                  color: c.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
