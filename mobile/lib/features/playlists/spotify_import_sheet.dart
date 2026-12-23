import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/local/spotify_importer.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import 'playlists_controller.dart';

/// Opens a bottom sheet letting the user import a Spotify playlist by URL
/// (zero-config via public embed) or by Exportify CSV / plain-text track list.
Future<int?> showSpotifyImportSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final c = context.colors;
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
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
    if (text.isEmpty) return;
    setState(() {
      if (_csvMode) {
        _csvCtrl.text = text;
      } else {
        _urlCtrl.text = text;
      }
      _error = null;
    });
  }

  Future<void> _runPreview() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _preview = null;
      _loading = true;
    });
    try {
      final importer = SpotifyImporter(deezer: ref.read(deezerClientProvider));
      final res = _csvMode
          ? await importer.previewFromCsv(
              _csvCtrl.text,
              customName: _nameCtrl.text,
            )
          : await importer.previewFromUrl(
              _urlCtrl.text,
              customName: _nameCtrl.text,
            );
      if (!mounted) return;
      setState(() {
        _preview = res;
        _nameCtrl.text = res.playlistName;
      });
    } catch (e) {
      if (!mounted) return;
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

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final name = _nameCtrl.text.trim().isEmpty
          ? preview.playlistName
          : _nameCtrl.text.trim();
      final playlistsCtrl = ref.read(playlistsProvider.notifier);
      final id = await playlistsCtrl.createPlaylist(
        name,
        description: preview.sourceUrl.isNotEmpty
            ? 'Imported from Spotify'
            : 'Imported from track list',
      );
      if (id == null) {
        throw Exception("Couldn't create playlist");
      }

      final db = ref.read(localDbProvider);
      final dataCtrl = ref.read(musicDataProvider.notifier);
      final dataState = ref.read(musicDataProvider);
      final dlCtrl = ref.read(downloadQueueProvider.notifier);

      for (final hit in matchedHits) {
        final song = hit.toSong();
        await db.addTrackToPlaylist(id, song);
        if (_alsoLike && !dataState.isLiked(song)) {
          await dataCtrl.toggleLike(song);
        }
        if (_alsoDownload && !dataState.downloadedDz.contains(hit.dz)) {
          // Queue in background without awaiting completion per track.
          dlCtrl.downloadSong(
            hit.dz,
            'sp-dl-${hit.dz}',
            onDownloaded: (dz) async {
              dataCtrl.markDownloaded(dz);
              await dataCtrl.refreshLibrary();
            },
          );
        }
      }

      await playlistsCtrl.refreshLocalData();
      ref
          .read(toastProvider.notifier)
          .show('Imported “$name” (${matchedHits.length} tracks)');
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: SingleChildScrollView(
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
            const SizedBox(height: 14),
            Text(
              'Import from Spotify',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: c.foreground,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Paste any public Spotify playlist link, or paste Exportify CSV / “Artist - Title” lines.',
              style: TextStyle(fontSize: 13, color: c.mutedForeground),
            ),
            const SizedBox(height: 14),

            // Mode toggle
            Row(
              children: [
                ChoiceChip(
                  label: const Text('Spotify URL'),
                  selected: !_csvMode,
                  onSelected: (_) => setState(() {
                    _csvMode = false;
                    _error = null;
                  }),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('CSV / Text'),
                  selected: _csvMode,
                  onSelected: (_) => setState(() {
                    _csvMode = true;
                    _error = null;
                  }),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _pasteClipboard,
                  icon: const Icon(LucideIcons.clipboardPaste, size: 16),
                  label: const Text('Paste'),
                ),
              ],
            ),
            const SizedBox(height: 10),

            if (!_csvMode)
              TextField(
                controller: _urlCtrl,
                style: TextStyle(color: c.foreground, fontSize: 14),
                decoration: const InputDecoration(
                  hintText: 'https://open.spotify.com/playlist/...',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              )
            else
              TextField(
                controller: _csvCtrl,
                maxLines: 5,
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

            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _loading ? null : _runPreview,
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: c.primaryForeground,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: const StadiumBorder(),
                ),
                child: _loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Preview & Match Tracks'),
              ),
            ),

            if (_preview != null) ...[
              const SizedBox(height: 18),
              Divider(color: c.border.withValues(alpha: 0.5)),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                style: TextStyle(
                  color: c.foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                decoration: const InputDecoration(
                  labelText: 'Playlist name',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(LucideIcons.circleCheck, size: 16, color: c.primary),
                  const SizedBox(width: 6),
                  Text(
                    '${_preview!.matchedCount} / ${_preview!.totalTracks} matched',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.foreground,
                    ),
                  ),
                ],
              ),
              if (_preview!.truncated) ...[
                const SizedBox(height: 6),
                Text(
                  'Note: Spotify embed caps at 100 tracks. Use CSV / Text for larger playlists.',
                  style: TextStyle(fontSize: 12, color: c.mutedForeground),
                ),
              ],
              const SizedBox(height: 8),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _alsoLike,
                onChanged: (v) => setState(() => _alsoLike = v ?? false),
                title: Text(
                  'Also add to Liked Songs',
                  style: TextStyle(fontSize: 13.5, color: c.foreground),
                ),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _alsoDownload,
                onChanged: (v) => setState(() => _alsoDownload = v ?? false),
                title: Text(
                  'Download all matched tracks',
                  style: TextStyle(fontSize: 13.5, color: c.foreground),
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _preview!.tracks.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final item = _preview!.tracks[i];
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: c.muted.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.spotify.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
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
                          Text(
                            item.match != null
                                ? '${item.match!.confidence}%'
                                : 'No match',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: item.match != null
                                  ? c.primary
                                  : c.destructive,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving || _preview!.matchedCount == 0
                      ? null
                      : _savePlaylist,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.primaryForeground,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: const StadiumBorder(),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text('Save Playlist (${_preview!.matchedCount})'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
