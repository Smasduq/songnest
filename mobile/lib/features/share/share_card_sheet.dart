import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/glass_container.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/playlist_mosaic.dart';
import '../../shared/widgets/song_artwork.dart';
import '../account/user_profile.dart';
import '../lyrics/lyrics_panel.dart';

enum ShareCardTheme {
  artwork('Artwork', Color(0xFF2D6659)),
  noir('Noir', Color(0xFF0A0A0D)),
  spotifyGreen('Green', Color(0xFF1DB954)),
  crimson('Crimson', Color(0xFF9F1239)),
  indigo('Indigo', Color(0xFF312E81));

  const ShareCardTheme(this.label, this.fallbackColor);

  final String label;
  final Color fallbackColor;
}

/// Captures a `RepaintBoundary` widget into crisp 3x PNG bytes.
Future<Uint8List?> captureBoundaryToPng(GlobalKey key) async {
  try {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

Future<File> _savePngBytes(Uint8List bytes, String filePrefix, {bool permanent = false}) async {
  final safePrefix = filePrefix
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final name = 'songnest_${safePrefix.isEmpty ? 'card' : safePrefix}_$stamp.png';

  Directory dir;
  if (permanent) {
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null && await downloads.exists()) {
        dir = Directory(p.join(downloads.path, 'Songnest'));
      } else {
        final docs = await getApplicationDocumentsDirectory();
        dir = Directory(p.join(docs.path, 'SharedCards'));
      }
    } catch (_) {
      final docs = await getApplicationDocumentsDirectory();
      dir = Directory(p.join(docs.path, 'SharedCards'));
    }
  } else {
    dir = await getTemporaryDirectory();
  }
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes);
  return file;
}

/// Opens Spotify-style branded Lyrics Share PNG studio with multi-line selector.
Future<void> showShareLyricsSheet(
  BuildContext context, {
  required Song track,
  required List<String> lines,
  int initialIndex = 0,
  Color? seedColor,
}) {
  return showLiquidGlassModalSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    borderRadius: 26,
    builder: (_) => _ShareLyricsStudioSheet(
      track: track,
      lines: lines,
      initialIndex: initialIndex,
      seedColor: seedColor,
    ),
  );
}

/// Opens branded Playlist Share PNG studio with Songnest logo & watermark.
Future<void> showSharePlaylistSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<String> covers,
  required List<Song> tracks,
  String creatorName = 'Songnest',
  Color? seedColor,
}) {
  return showLiquidGlassModalSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    borderRadius: 26,
    builder: (_) => _SharePlaylistStudioSheet(
      title: title,
      subtitle: subtitle,
      covers: covers,
      tracks: tracks,
      creatorName: creatorName,
      seedColor: seedColor,
    ),
  );
}

/// Opens branded User Profile Share PNG studio with Songnest logo & watermark.
Future<void> showShareProfileSheet(
  BuildContext context, {
  required UserProfile profile,
  required int likedCount,
  required int playlistCount,
  required int offlineCount,
  required int recentCount,
  List<Song> topRecent = const [],
}) {
  return showLiquidGlassModalSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    borderRadius: 26,
    builder: (_) => _ShareProfileStudioSheet(
      profile: profile,
      likedCount: likedCount,
      playlistCount: playlistCount,
      offlineCount: offlineCount,
      recentCount: recentCount,
      topRecent: topRecent,
    ),
  );
}

class _ShareLyricsStudioSheet extends StatefulWidget {
  const _ShareLyricsStudioSheet({
    required this.track,
    required this.lines,
    required this.initialIndex,
    this.seedColor,
  });

  final Song track;
  final List<String> lines;
  final int initialIndex;
  final Color? seedColor;

  @override
  State<_ShareLyricsStudioSheet> createState() =>
      _ShareLyricsStudioSheetState();
}

class _ShareLyricsStudioSheetState extends State<_ShareLyricsStudioSheet> {
  final GlobalKey _cardKey = GlobalKey();
  ShareCardTheme _cardTheme = ShareCardTheme.artwork;
  late final Set<int> _selectedIndices;
  bool _busy = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _selectedIndices = {};
    if (widget.lines.isNotEmpty) {
      final start = widget.initialIndex.clamp(0, widget.lines.length - 1);
      for (var i = start; i < widget.lines.length && _selectedIndices.length < 4; i++) {
        _selectedIndices.add(i);
      }
    }
  }

  Color _cardBg() {
    if (_cardTheme == ShareCardTheme.artwork) {
      return spotifyLyricsSurfaceColor(widget.seedColor);
    }
    return _cardTheme.fallbackColor;
  }

  List<String> get _chosenLines {
    if (widget.lines.isEmpty) {
      return ['“${widget.track.title}”'];
    }
    final sorted = _selectedIndices.toList()..sort();
    return [for (final idx in sorted) widget.lines[idx]];
  }

  Future<void> _export({required bool saveOnly}) async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final bytes = await captureBoundaryToPng(_cardKey);
      if (bytes == null) throw Exception('Could not render PNG card');
      final file = await _savePngBytes(
        bytes,
        'lyrics_${widget.track.title}',
        permanent: saveOnly,
      );
      if (saveOnly) {
        if (mounted) {
          setState(() => _feedback = 'Saved PNG to ${file.path}');
        }
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path)],
            text:
                '${_chosenLines.join('\n')}\n— ${widget.track.title} by ${widget.track.artist} · Shared via Songnest',
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _feedback = 'Share error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bg = _cardBg();
    final isBrightGreen = _cardTheme == ShareCardTheme.spotifyGreen;
    final fg = isBrightGreen ? Colors.black : Colors.white;

    return _ShareStudioScaffold(
      title: 'Share Lyrics',
      subtitle: 'Tap up to 5 lines below, pick a card color, and export as PNG.',
      selectedTheme: _cardTheme,
      artworkSwatch: spotifyLyricsSurfaceColor(widget.seedColor),
      onSelectTheme: (t) => setState(() => _cardTheme = t),
      busy: _busy,
      feedback: _feedback,
      onSharePng: () => _export(saveOnly: false),
      onSavePng: () => _export(saveOnly: true),
      cardPreview: RepaintBoundary(
        key: _cardKey,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            gradient: _cardTheme == ShareCardTheme.noir
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF18181D), Color(0xFF060608)],
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  SongArtwork(
                    url: widget.track.coverUrl,
                    width: 48,
                    height: 48,
                    borderRadius: 10,
                    iconSize: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: fg,
                          ),
                        ),
                        Text(
                          widget.track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: fg.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              for (final line in _chosenLines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Text(
                    line,
                    style: TextStyle(
                      fontSize: 21,
                      height: 1.28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.4,
                      color: fg,
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              _SongnestWatermarkFooter(foreground: fg),
            ],
          ),
        ),
      ),
      extraContent: widget.lines.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SELECT LINES (${_selectedIndices.length}/5)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.8,
                    color: c.mutedForeground,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 148,
                  child: ListView.builder(
                    itemCount: widget.lines.length,
                    itemBuilder: (_, i) {
                      final picked = _selectedIndices.contains(i);
                      return InkWell(
                        onTap: () {
                          setState(() {
                            if (picked && _selectedIndices.length > 1) {
                              _selectedIndices.remove(i);
                            } else if (!picked && _selectedIndices.length < 5) {
                              _selectedIndices.add(i);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: picked
                                ? c.primary.withValues(alpha: 0.16)
                                : c.muted.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: picked ? c.primary : Colors.transparent,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                picked
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 17,
                                color: picked ? c.primary : c.mutedForeground,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  widget.lines[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: picked
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: c.foreground,
                                  ),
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
            ),
    );
  }
}

class _SharePlaylistStudioSheet extends StatefulWidget {
  const _SharePlaylistStudioSheet({
    required this.title,
    required this.subtitle,
    required this.covers,
    required this.tracks,
    required this.creatorName,
    this.seedColor,
  });

  final String title;
  final String subtitle;
  final List<String> covers;
  final List<Song> tracks;
  final String creatorName;
  final Color? seedColor;

  @override
  State<_SharePlaylistStudioSheet> createState() =>
      _SharePlaylistStudioSheetState();
}

class _SharePlaylistStudioSheetState extends State<_SharePlaylistStudioSheet> {
  final GlobalKey _cardKey = GlobalKey();
  ShareCardTheme _cardTheme = ShareCardTheme.noir;
  bool _busy = false;
  String? _feedback;

  Color _cardBg() {
    if (_cardTheme == ShareCardTheme.artwork) {
      return spotifyLyricsSurfaceColor(widget.seedColor);
    }
    return _cardTheme.fallbackColor;
  }

  Future<void> _export({required bool saveOnly}) async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final bytes = await captureBoundaryToPng(_cardKey);
      if (bytes == null) throw Exception('Could not render PNG card');
      final file = await _savePngBytes(
        bytes,
        'playlist_${widget.title}',
        permanent: saveOnly,
      );
      if (saveOnly) {
        if (mounted) setState(() => _feedback = 'Saved PNG to ${file.path}');
      } else {
        final previewLines = widget.tracks
            .take(8)
            .map((t) => '• ${t.artist} - ${t.title}')
            .join('\n');
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path)],
            text:
                '${widget.title} (${widget.tracks.length} tracks)\n$previewLines\n\nShared via Songnest',
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _feedback = 'Share error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyTracklist() async {
    final text = widget.tracks
        .map((t) => '${t.artist} - ${t.title}')
        .join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      setState(() => _feedback = 'Copied ${widget.tracks.length} tracks to clipboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = _cardBg();
    final isBrightGreen = _cardTheme == ShareCardTheme.spotifyGreen;
    final fg = isBrightGreen ? Colors.black : Colors.white;

    return _ShareStudioScaffold(
      title: 'Share Playlist',
      subtitle: 'Export a branded Songnest PNG card or copy the full tracklist.',
      selectedTheme: _cardTheme,
      artworkSwatch: spotifyLyricsSurfaceColor(widget.seedColor),
      onSelectTheme: (t) => setState(() => _cardTheme = t),
      busy: _busy,
      feedback: _feedback,
      onSharePng: () => _export(saveOnly: false),
      onSavePng: () => _export(saveOnly: true),
      secondaryActionLabel: 'Copy Tracklist',
      secondaryActionIcon: Icons.copy_rounded,
      onSecondaryAction: _copyTracklist,
      cardPreview: RepaintBoundary(
        key: _cardKey,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            gradient: _cardTheme == ShareCardTheme.noir
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1B1B22), Color(0xFF060608)],
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  PlaylistMosaic(
                    covers: widget.covers,
                    size: 92,
                    borderRadius: 14,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: fg.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'PLAYLIST',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.4,
                              color: fg,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20,
                            height: 1.15,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                            color: fg,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.creatorName} · ${widget.tracks.length} tracks',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: fg.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (widget.tracks.isNotEmpty) ...[
                const SizedBox(height: 16),
                for (final t in widget.tracks.take(4))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.music_note_rounded,
                          size: 14,
                          color: fg.withValues(alpha: 0.7),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${t.title} — ${t.artist}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: fg.withValues(alpha: 0.92),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              _SongnestWatermarkFooter(foreground: fg),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareProfileStudioSheet extends StatefulWidget {
  const _ShareProfileStudioSheet({
    required this.profile,
    required this.likedCount,
    required this.playlistCount,
    required this.offlineCount,
    required this.recentCount,
    required this.topRecent,
  });

  final UserProfile profile;
  final int likedCount;
  final int playlistCount;
  final int offlineCount;
  final int recentCount;
  final List<Song> topRecent;

  @override
  State<_ShareProfileStudioSheet> createState() =>
      _ShareProfileStudioSheetState();
}

class _ShareProfileStudioSheetState extends State<_ShareProfileStudioSheet> {
  final GlobalKey _cardKey = GlobalKey();
  ShareCardTheme _cardTheme = ShareCardTheme.noir;
  bool _busy = false;
  String? _feedback;

  Color _cardBg() {
    if (_cardTheme == ShareCardTheme.artwork) {
      return spotifyLyricsSurfaceColor(widget.profile.avatarColor);
    }
    return _cardTheme.fallbackColor;
  }

  Future<void> _export({required bool saveOnly}) async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final bytes = await captureBoundaryToPng(_cardKey);
      if (bytes == null) throw Exception('Could not render PNG card');
      final file = await _savePngBytes(
        bytes,
        'profile_${widget.profile.displayName}',
        permanent: saveOnly,
      );
      if (saveOnly) {
        if (mounted) setState(() => _feedback = 'Saved PNG to ${file.path}');
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path)],
            text:
                '${widget.profile.displayName} (${widget.profile.handle}) on Songnest · ${widget.playlistCount} playlists · ${widget.likedCount} liked songs',
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _feedback = 'Share error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = _cardBg();
    final isBrightGreen = _cardTheme == ShareCardTheme.spotifyGreen;
    final fg = isBrightGreen ? Colors.black : Colors.white;
    final avatarBytes = widget.profile.avatarBytes;

    return _ShareStudioScaffold(
      title: 'Share Profile Card',
      subtitle: 'Export your Songnest listening card as a branded PNG.',
      selectedTheme: _cardTheme,
      artworkSwatch: spotifyLyricsSurfaceColor(widget.profile.avatarColor),
      onSelectTheme: (t) => setState(() => _cardTheme = t),
      busy: _busy,
      feedback: _feedback,
      onSharePng: () => _export(saveOnly: false),
      onSavePng: () => _export(saveOnly: true),
      cardPreview: RepaintBoundary(
        key: _cardKey,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            gradient: _cardTheme == ShareCardTheme.noir
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1D1D24), Color(0xFF060608)],
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: widget.profile.avatarColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: fg.withValues(alpha: 0.28),
                        width: 2,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: avatarBytes != null
                        ? Image.memory(
                            avatarBytes,
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                          )
                        : Text(
                            widget.profile.initials,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: Colors.black,
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.profile.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                            color: fg,
                          ),
                        ),
                        Text(
                          widget.profile.handle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: fg.withValues(alpha: 0.78),
                          ),
                        ),
                        if (widget.profile.bio.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            widget.profile.bio,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: fg.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _ProfileCardStat(
                    label: 'Liked',
                    value: '${widget.likedCount}',
                    fg: fg,
                  ),
                  _ProfileCardStat(
                    label: 'Playlists',
                    value: '${widget.playlistCount}',
                    fg: fg,
                  ),
                  _ProfileCardStat(
                    label: 'Offline',
                    value: '${widget.offlineCount}',
                    fg: fg,
                  ),
                  _ProfileCardStat(
                    label: 'Played',
                    value: '${widget.recentCount}',
                    fg: fg,
                  ),
                ],
              ),
              if (widget.topRecent.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'RECENT ROTATION',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                    color: fg.withValues(alpha: 0.68),
                  ),
                ),
                const SizedBox(height: 6),
                for (final song in widget.topRecent.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '♪ ${song.title} · ${song.artist}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: fg.withValues(alpha: 0.92),
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              _SongnestWatermarkFooter(foreground: fg),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileCardStat extends StatelessWidget {
  const _ProfileCardStat({
    required this.label,
    required this.value,
    required this.fg,
  });

  final String label;
  final String value;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: fg.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: fg,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: fg.withValues(alpha: 0.78),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Official Songnest logo + watermark footer stamped onto every shared PNG card.
class _SongnestWatermarkFooter extends StatelessWidget {
  const _SongnestWatermarkFooter({required this.foreground});

  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const SongnestLogoMark(size: 24),
        const SizedBox(width: 8),
        Text(
          'SONGNEST',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 2.0,
            color: foreground,
          ),
        ),
        const Spacer(),
        Text(
          'Shared via Songnest',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: foreground.withValues(alpha: 0.72),
          ),
        ),
      ],
    );
  }
}

class _ShareStudioScaffold extends StatelessWidget {
  const _ShareStudioScaffold({
    required this.title,
    required this.subtitle,
    required this.selectedTheme,
    required this.artworkSwatch,
    required this.onSelectTheme,
    required this.cardPreview,
    required this.busy,
    required this.onSharePng,
    required this.onSavePng,
    this.feedback,
    this.extraContent,
    this.secondaryActionLabel,
    this.secondaryActionIcon,
    this.onSecondaryAction,
  });

  final String title;
  final String subtitle;
  final ShareCardTheme selectedTheme;
  final Color artworkSwatch;
  final ValueChanged<ShareCardTheme> onSelectTheme;
  final Widget cardPreview;
  final bool busy;
  final VoidCallback onSharePng;
  final VoidCallback onSavePng;
  final String? feedback;
  final Widget? extraContent;
  final String? secondaryActionLabel;
  final IconData? secondaryActionIcon;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (_, scrollCtrl) {
        return Column(
          children: [
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                color: c.foreground,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: c.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.close_rounded, color: c.mutedForeground),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  cardPreview,
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final t in ShareCardTheme.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              selected: selectedTheme == t,
                              onSelected: (_) => onSelectTheme(t),
                              avatar: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: t == ShareCardTheme.artwork
                                      ? artworkSwatch
                                      : t.fallbackColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.5),
                                  ),
                                ),
                              ),
                              label: Text(t.label),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (extraContent != null) ...[
                    const SizedBox(height: 14),
                    extraContent!,
                  ],
                  if (feedback != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        feedback!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.foreground,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              decoration: BoxDecoration(
                color: c.card,
                border: Border(
                  top: BorderSide(color: c.border.withValues(alpha: 0.5)),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: busy ? null : onSharePng,
                          style: FilledButton.styleFrom(
                            backgroundColor: c.primary,
                            foregroundColor: c.primaryForeground,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          icon: busy
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: c.primaryForeground,
                                  ),
                                )
                              : const Icon(Icons.share_rounded, size: 18),
                          label: const Text('Share PNG'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: busy ? null : onSavePng,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 13,
                          ),
                        ),
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Save PNG'),
                      ),
                    ],
                  ),
                  if (secondaryActionLabel != null &&
                      onSecondaryAction != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : onSecondaryAction,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        icon: Icon(
                          secondaryActionIcon ?? Icons.copy_rounded,
                          size: 17,
                        ),
                        label: Text(secondaryActionLabel!),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
