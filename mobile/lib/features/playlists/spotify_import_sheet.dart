import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/platform/platform_utils.dart';
import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/local/spotify_importer.dart';
import '../../core/local/universal_playlist_importer.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import 'playlists_controller.dart';

enum _TrackFilter { all, matched, unmatched }

/// Opens a bottom sheet letting the user import a Spotify playlist by URL
/// (zero-config via public embed) or by Exportify CSV / plain-text track list.
Future<int?> showSpotifyImportSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  return showLiquidGlassModalSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    borderRadius: 26,
    builder: (_) => const _SpotifyImportSheet(),
  );
}

class _SpotifyImportSheet extends ConsumerStatefulWidget {
  const _SpotifyImportSheet();

  @override
  ConsumerState<_SpotifyImportSheet> createState() =>
      _SpotifyImportSheetState();
}

class _SpotifyImportSheetState extends ConsumerState<_SpotifyImportSheet> {
  bool _csvMode = false;
  final _urlCtrl = TextEditingController();
  final _csvCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  bool _loading = false;
  bool _saving = false;
  bool _alsoLike = false;
  bool _alsoDownload = false;
  String? _error;
  SpotifyPreviewResult? _preview;
  PlaylistPlatform _detectedPlatform = PlaylistPlatform.unknown;

  String _statusText = '';
  int _completed = 0;
  int _total = 0;
  String _currentTrack = '';
  _TrackFilter _filter = _TrackFilter.all;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _csvCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      ref.read(toastProvider.notifier).show('Clipboard is empty');
      return;
    }
    Haptics.lightImpact();
    setState(() {
      if (_csvMode) {
        _csvCtrl.text = text;
      } else {
        _urlCtrl.text = text;
        _detectedPlatform = detectPlaylistPlatform(text);
      }
      _error = null;
    });
    if (!_csvMode &&
        detectPlaylistPlatform(text) != PlaylistPlatform.unknown &&
        !_loading) {
      await _runPreview();
    }
  }

  Future<void> _runPreview() async {
    FocusScope.of(context).unfocus();
    final input = _csvMode ? _csvCtrl.text.trim() : _urlCtrl.text.trim();
    if (input.isEmpty) {
      setState(() {
        _error = _csvMode
            ? 'Paste a CSV export or track list first.'
            : 'Paste a YouTube Music, Spotify, Deezer, Apple Music, or SoundCloud playlist URL.';
      });
      return;
    }
    final platform = _csvMode
        ? PlaylistPlatform.unknown
        : detectPlaylistPlatform(input);
    Haptics.selectionClick();
    setState(() {
      _error = null;
      _preview = null;
      _loading = true;
      _detectedPlatform = platform;
      _statusText = _csvMode
          ? 'Reading track list...'
          : 'Connecting to ${platform.label}...';
      _completed = 0;
      _total = 0;
      _currentTrack = '';
      _filter = _TrackFilter.all;
    });
    try {
      final importer = UniversalPlaylistImporter(
        deezer: ref.read(deezerClientProvider),
      );
      final SpotifyPreviewResult res;
      if (_csvMode) {
        res = await importer.previewFromCsv(
          _csvCtrl.text,
          customName: _nameCtrl.text,
          onStatus: (s) {
            if (mounted) setState(() => _statusText = s);
          },
          onProgress: (done, total, track) {
            if (mounted) {
              setState(() {
                _completed = done;
                _total = total;
                _currentTrack = track;
              });
            }
          },
        );
      } else {
        final pulled = await importer.previewFromUrl(
          _urlCtrl.text,
          customName: _nameCtrl.text,
          onStatus: (s) {
            if (mounted) setState(() => _statusText = s);
          },
          onProgress: (done, total, track) {
            if (mounted) {
              setState(() {
                _completed = done;
                _total = total;
                _currentTrack = track;
              });
            }
          },
        );
        res = pulled.result;
        _detectedPlatform = pulled.platform;
      }
      if (!mounted) return;
      Haptics.mediumImpact();
      setState(() {
        _preview = res;
        _nameCtrl.text = res.playlistName;
      });
    } catch (e) {
      if (!mounted) return;
      Haptics.heavyImpact();
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _savePlaylist() async {
    final preview = _preview;
    if (preview == null) return;
    final matchedHits = preview.tracks
        .map((t) => t.match?.hit)
        .whereType<SearchHit>()
        .toList();
    if (matchedHits.isEmpty) {
      setState(() => _error = 'No matched tracks to save.');
      return;
    }

    Haptics.mediumImpact();
    setState(() {
      _saving = true;
      _error = null;
      _completed = 0;
      _total = matchedHits.length;
      _statusText = 'Saving playlist...';
    });
    try {
      final name = _nameCtrl.text.trim().isEmpty
          ? preview.playlistName
          : _nameCtrl.text.trim();
      final playlistsCtrl = ref.read(playlistsProvider.notifier);
      final id = await playlistsCtrl.createPlaylist(
        name,
        description: preview.sourceUrl.isNotEmpty
            ? 'Auto-pulled from ${_detectedPlatform.label}'
            : 'Imported from track list',
        sourceUrl: preview.sourceUrl,
        sourcePlatform: preview.sourceUrl.isNotEmpty
            ? _detectedPlatform.key
            : '',
      );
      if (id == null) {
        throw Exception("Couldn't create playlist");
      }

      final db = ref.read(localDbProvider);
      final dataCtrl = ref.read(musicDataProvider.notifier);
      final dataState = ref.read(musicDataProvider);
      final dlCtrl = ref.read(downloadQueueProvider.notifier);

      for (var i = 0; i < matchedHits.length; i++) {
        final hit = matchedHits[i];
        final song = hit.toSong();
        await db.addTrackToPlaylist(id, song);
        if (_alsoLike && !dataState.isLiked(song)) {
          await dataCtrl.toggleLike(song);
        }
        if (_alsoDownload && !dataState.downloadedDz.contains(hit.dz)) {
          dlCtrl.downloadSong(
            hit.dz,
            'sp-dl-${hit.dz}',
            onDownloaded: (dz) async {
              dataCtrl.markDownloaded(dz);
              await dataCtrl.refreshLibrary();
            },
          );
        }
        if (mounted && (i % 5 == 0 || i == matchedHits.length - 1)) {
          setState(() {
            _completed = i + 1;
            _currentTrack = hit.title;
          });
        }
      }

      await playlistsCtrl.refreshLocalData();
      ref.read(toastProvider.notifier).show(
            _alsoDownload
                ? 'Saved “$name” & queued ${matchedHits.length} downloads'
                : 'Imported “$name” (${matchedHits.length} tracks)',
          );
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _saving = false;
        });
      }
    }
  }

  List<SpotifyPreviewItem> _filteredTracks(SpotifyPreviewResult preview) {
    switch (_filter) {
      case _TrackFilter.all:
        return preview.tracks;
      case _TrackFilter.matched:
        return preview.tracks.where((t) => t.match != null).toList();
      case _TrackFilter.unmatched:
        return preview.tracks.where((t) => t.match == null).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final preview = _preview;
    final visibleTracks =
        preview != null ? _filteredTracks(preview) : const <SpotifyPreviewItem>[];

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: c.mutedForeground.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Auto-Pull Playlist',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: c.foreground,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(LucideIcons.x, size: 20, color: c.mutedForeground),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            Text(
              'Auto-pull from YouTube Music, YouTube, Spotify, Deezer, Apple Music, SoundCloud, or paste CSV / “Artist - Title” lines.',
              style: TextStyle(fontSize: 13, color: c.mutedForeground),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final plat in const [
                    PlaylistPlatform.youtubeMusic,
                    PlaylistPlatform.spotify,
                    PlaylistPlatform.deezer,
                    PlaylistPlatform.appleMusic,
                    PlaylistPlatform.soundcloud,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _detectedPlatform == plat
                              ? plat.badgeColor.withValues(alpha: 0.24)
                              : c.muted,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _detectedPlatform == plat
                                ? plat.badgeColor
                                : Colors.transparent,
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: plat.badgeColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              plat.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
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
            const SizedBox(height: 12),

            // Mode toggle + Paste
            Row(
              children: [
                ChoiceChip(
                  label: const Text('Playlist URL'),
                  selected: !_csvMode,
                  onSelected: _loading || _saving
                      ? null
                      : (_) => setState(() {
                            _csvMode = false;
                            _error = null;
                          }),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('CSV / Text'),
                  selected: _csvMode,
                  onSelected: _loading || _saving
                      ? null
                      : (_) => setState(() {
                            _csvMode = true;
                            _error = null;
                          }),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _loading || _saving ? null : _pasteClipboard,
                  icon: const Icon(LucideIcons.clipboardPaste, size: 16),
                  label: const Text('Paste'),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Input field with clear button
            if (!_csvMode)
              TextField(
                controller: _urlCtrl,
                enabled: !_loading && !_saving,
                style: TextStyle(color: c.foreground, fontSize: 14),
                onSubmitted: (_) => _runPreview(),
                decoration: InputDecoration(
                  hintText: 'https://open.spotify.com/playlist/...',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  suffixIcon: _urlCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(LucideIcons.x, size: 16),
                          onPressed: () => setState(() {
                            _urlCtrl.clear();
                            _preview = null;
                            _error = null;
                          }),
                        )
                      : null,
                ),
              )
            else
              TextField(
                controller: _csvCtrl,
                enabled: !_loading && !_saving,
                maxLines: 4,
                style: TextStyle(color: c.foreground, fontSize: 13.5),
                decoration: const InputDecoration(
                  hintText: 'M83 - Midnight City\nFrank Ocean - Nights',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),

            if (_error != null) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: c.destructive.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.circleAlert,
                        size: 16, color: c.destructive),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(fontSize: 13, color: c.destructive),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Progress bar during matching or saving
            if (_loading || _saving) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.muted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _statusText,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: c.foreground,
                            ),
                          ),
                        ),
                        if (_total > 0)
                          Text(
                            '$_completed / $_total (${((_completed / _total) * 100).round()}%)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: c.primary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _total > 0 ? _completed / _total : null,
                        minHeight: 8,
                        backgroundColor: c.border.withValues(alpha: 0.55),
                        valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                      ),
                    ),
                    if (_currentTrack.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        _currentTrack,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 12, color: c.mutedForeground),
                      ),
                    ],
                  ],
                ),
              ),
            ] else if (preview == null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _runPreview,
                  icon: const Icon(LucideIcons.sparkles, size: 17),
                  label: const Text('Preview & Match Tracks'),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.primaryForeground,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ],

            // Preview area (scrollable track list + sticky Save footer)
            if (preview != null && !_loading && !_saving) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  if (preview.coverUrl.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(
                        preview.coverUrl,
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: 56,
                          height: 56,
                          color: c.muted,
                          child: Icon(LucideIcons.listMusic,
                              color: c.mutedForeground),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: TextField(
                      controller: _nameCtrl,
                      style: TextStyle(
                        color: c.foreground,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Playlist name',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Filter chips: All / Matched / Unmatched
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: Text('All (${preview.totalTracks})'),
                      selected: _filter == _TrackFilter.all,
                      onSelected: (_) =>
                          setState(() => _filter = _TrackFilter.all),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text('Matched (${preview.matchedCount})'),
                      selected: _filter == _TrackFilter.matched,
                      onSelected: (_) =>
                          setState(() => _filter = _TrackFilter.matched),
                    ),
                    if (preview.totalTracks > preview.matchedCount) ...[
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: Text(
                          'Unmatched (${preview.totalTracks - preview.matchedCount})',
                        ),
                        selected: _filter == _TrackFilter.unmatched,
                        onSelected: (_) =>
                            setState(() => _filter = _TrackFilter.unmatched),
                      ),
                    ],
                  ],
                ),
              ),
              if (preview.truncated) ...[
                const SizedBox(height: 6),
                Text(
                  preview.totalInPlaylist != null
                      ? 'Loaded ${preview.totalTracks} of ${preview.totalInPlaylist} tracks (URL limit: $kMaxSpotifyImportTracks). Use CSV / Text for even larger playlists.'
                      : 'Loaded first ${preview.totalTracks} tracks. Use CSV / Text if more tracks exist.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: c.mutedForeground,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _alsoLike,
                      onChanged: (v) => setState(() => _alsoLike = v ?? false),
                      title: Text(
                        'Like all',
                        style: TextStyle(fontSize: 13, color: c.foreground),
                      ),
                    ),
                  ),
                  Expanded(
                    child: CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _alsoDownload,
                      onChanged: (v) =>
                          setState(() => _alsoDownload = v ?? false),
                      title: Text(
                        'Download all',
                        style: TextStyle(fontSize: 13, color: c.foreground),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Expanded(
                child: ListView.separated(
                  itemCount: visibleTracks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final item = visibleTracks[i];
                    final matched = item.match;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: c.muted.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          if (matched != null && matched.hit.cover.isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                matched.hit.cover,
                                width: 38,
                                height: 38,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 38,
                                  height: 38,
                                  color: c.muted,
                                ),
                              ),
                            )
                          else
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: c.muted,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                matched != null
                                    ? LucideIcons.music
                                    : LucideIcons.circleX,
                                size: 16,
                                color: matched != null
                                    ? c.mutedForeground
                                    : c.destructive,
                              ),
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.spotify.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: c.foreground,
                                  ),
                                ),
                                Text(
                                  item.spotify.artist.isEmpty
                                      ? 'Unknown artist'
                                      : item.spotify.artist,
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
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: (matched != null ? c.primary : c.destructive)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              matched != null
                                  ? '${matched.confidence}%'
                                  : 'No match',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: matched != null
                                    ? c.primary
                                    : c.destructive,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _runPreview,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Re-match'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          preview.matchedCount == 0 ? null : _savePlaylist,
                      icon: const Icon(LucideIcons.check, size: 17),
                      label: Text('Save Playlist (${preview.matchedCount})'),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: c.primaryForeground,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
