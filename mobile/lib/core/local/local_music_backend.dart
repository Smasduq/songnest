import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../api/music_api_client.dart';
import '../api/music_backend.dart';
import '../models/music_models.dart';
import 'deezer_client.dart';
import 'innertube_resolver.dart';
import 'local_database.dart';
import 'lrc_parser.dart';

const List<String> _kVetoVersions = [
  'karaoke',
  'instrumental',
  'slowed',
  'sped up',
  'nightcore',
  '8d audio',
  'cover',
  'reaction',
  'live at',
  'live from',
  'concert',
  'acoustic',
  'remix',
  'mashup',
  'parody',
];

/// Pure on-device Dart backend implementing the exact same contract as
/// `crates/server`, enabling standalone Android playback, search, charts,
/// downloads, likes, and offline time-synced lyrics without a PC or server.
class LocalMusicBackend implements MusicBackend {
  LocalMusicBackend({
    LocalMusicDatabase? db,
    DeezerClient? deezer,
    InnerTubeStreamResolver? streamResolver,
    http.Client Function()? clientFactory,
  })  : _db = db ?? LocalMusicDatabase(),
        _deezer = deezer ?? DeezerClient(clientFactory: clientFactory),
        _streamResolver = streamResolver ??
            InnerTubeStreamResolver(clientFactory: clientFactory),
        _clientFactory = clientFactory ?? http.Client.new;

  final LocalMusicDatabase _db;
  final DeezerClient _deezer;
  final InnerTubeStreamResolver _streamResolver;
  final http.Client Function() _clientFactory;

  final Map<String, ({String url, DateTime expiresAt})> _urlCache = {};
  final List<DownloadJob> _jobs = [];
  int _nextJobId = 1;

  Future<({int tracks, int liked, int lyrics, int matches})> databaseStats() =>
      _db.stats();

  Future<void> clearMatchCache() async {
    _urlCache.clear();
    await _db.clearMatchCache();
  }

  @override
  Future<HealthStatus> fetchHealth() async {
    // Standalone engine is always locally ready; SQLite opens immediately.
    await _db.database;
    return const HealthStatus(
      backend: 'on-device',
      authed: false,
      ytDlp: 'youtube_explode_dart',
      queueDepth: 0,
      cooldownSecs: 0,
    );
  }

  @override
  Future<List<Song>> fetchLibrary() => _db.getLibraryTracks();

  @override
  Future<void> deleteTrack(int dbId) async {
    final row = await _db.getTrackRawById(dbId);
    if (row == null) {
      throw const MusicApiException('already gone', statusCode: 404);
    }
    final audioPath = row['path'] as String? ?? '';
    final coverPath = row['cover_path'] as String? ?? '';
    final dz = (row['deezer_id'] as num?)?.toInt();
    final videoId = row['video_id'] as String? ?? '';

    if (audioPath.isNotEmpty) {
      final f = File(audioPath);
      if (await f.exists()) {
        await f.delete();
      }
    }
    if (coverPath.isNotEmpty) {
      final cf = File(coverPath);
      if (await cf.exists()) {
        await cf.delete();
      }
    }
    _urlCache.remove(videoId);
    await _db.deleteTrackRow(dbId, deezerId: dz);
  }

  @override
  Future<List<SearchHit>> searchSongs(String query) =>
      _deezer.searchSongs(query);

  @override
  Future<List<SearchHit>> fetchAutocomplete(String query) =>
      _deezer.fetchAutocomplete(query);

  @override
  Future<List<SearchHit>> fetchSuggestions() => _deezer.fetchSuggestions();

  @override
  Future<Song> resolveTrack(int dz, {bool fresh = false}) async {
    // 1. Check downloaded local file first unless user explicitly asked for fresh match.
    if (!fresh) {
      final local = await _db.getTrackByDeezerId(dz);
      if (local != null && local.streamUrl.startsWith('file://')) {
        final f = File(local.streamUrl.substring(7));
        if (await f.exists()) return local;
      }
    }

    // 2. Fetch authoritative Deezer track info.
    final hit = await _deezer.fetchTrack(dz);

    // 3. Match YouTube video ID (cached unless fresh=true).
    final yt = YoutubeExplode();
    try {
      String? videoId = fresh ? null : await _db.getCachedMatch(dz);
      if (videoId == null || videoId.isEmpty) {
        final matched = await _matchYoutubeVideo(yt, hit);
        if (matched == null) {
          throw const MusicApiException(
            'full track not found — try another song',
            statusCode: 404,
          );
        }
        videoId = matched.videoId;
        await _db.saveMatch(dz, videoId, matched.score);
      }

      // 4. Resolve direct audio stream URL (45-min in-memory cache).
      final cached = _urlCache[videoId];
      final String streamUrl;
      if (!fresh &&
          cached != null &&
          DateTime.now().isBefore(cached.expiresAt)) {
        streamUrl = cached.url;
      } else {
        final streamInfo =
            await _streamResolver.resolveAudio(videoId, ytFallback: yt);
        streamUrl = streamInfo.url;
        _urlCache[videoId] = (
          url: streamUrl,
          expiresAt: DateTime.now().add(const Duration(minutes: 45)),
        );
      }

      return Song(
        id: 'dz-${hit.dz}',
        title: hit.title,
        artist: hit.artist,
        album: hit.album,
        duration: hit.duration,
        coverUrl: hit.cover,
        streamUrl: streamUrl,
        deezerId: hit.dz,
      );
    } finally {
      yt.close();
    }
  }

  Future<({String videoId, int score})?> _matchYoutubeVideo(
    YoutubeExplode yt,
    SearchHit hit,
  ) async {
    final queries = [
      '${hit.artist} ${hit.title} official audio',
      '${hit.artist} ${hit.title}',
    ];

    final seen = <String>{};
    final candidates = <Video>[];
    for (final q in queries) {
      try {
        final results = await yt.search
            .search(q)
            .timeout(const Duration(seconds: 15));
        for (final v in results.take(8)) {
          if (seen.add(v.id.value)) candidates.add(v);
        }
        if (candidates.length >= 6) break;
      } catch (_) {
        // Try next query.
      }
    }
    if (candidates.isEmpty) return null;

    final wantedTitle = hit.title.toLowerCase();
    final wantedArtist = hit.artist.toLowerCase();
    final titleTokens = _tokens(normalizeLyricTitle(hit.title));
    final artistTokens = _tokens(hit.artist);

    Video? best;
    var bestScore = -10000;

    for (final v in candidates) {
      final vTitle = v.title.toLowerCase();
      final vAuthor = v.author.toLowerCase();
      var score = 0;

      // Duration scoring
      final durSecs = v.duration?.inSeconds;
      if (durSecs != null && hit.duration > 0) {
        final diff = (durSecs - hit.duration).abs();
        if (diff <= 3) {
          score += 50;
        } else if (diff <= 8) {
          score += 35;
        } else if (diff <= 18) {
          score += 15;
        } else if (diff > 60) {
          score -= 80;
        } else if (diff > 30) {
          score -= 35;
        }
      }

      // Title token matches
      for (final tok in titleTokens) {
        if (vTitle.contains(tok)) score += 12;
      }
      // Artist matches in title or channel name
      for (final tok in artistTokens) {
        if (vTitle.contains(tok) || vAuthor.contains(tok)) score += 10;
      }

      // Official/Topic boosts
      if (vAuthor.endsWith(' - topic')) score += 30;
      if (vAuthor.contains('vevo') || vTitle.contains('official audio')) {
        score += 18;
      }
      if (vAuthor.contains(wantedArtist)) score += 12;

      // Veto undemanded versions (karaoke, live, slowed, cover, etc.)
      for (final bad in _kVetoVersions) {
        if (vTitle.contains(bad) && !wantedTitle.contains(bad)) {
          score -= 55;
        }
      }

      if (score > bestScore) {
        bestScore = score;
        best = v;
      }
    }

    if (best == null) return null;
    return (videoId: best.id.value, score: bestScore);
  }

  static Set<String> _tokens(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.length >= 2)
      .toSet();

  // --- Likes ---

  @override
  Future<List<LikedRow>> fetchLikedRows() => _db.getLikedRows();

  @override
  Future<void> setLiked(Song song, bool liked) async {
    final key = likeKeyFor(song);
    if (key == null) throw const MusicApiException('unlikeable song');
    if (liked) {
      await _db.upsertLike(
        key: key,
        title: song.title,
        artist: song.artist,
        album: song.album,
        cover: song.coverUrl,
      );
    } else {
      await _db.deleteLike(key);
    }
  }

  @override
  Future<({int tracksUpdated, int likesUpdated})> refreshArtists() async =>
      (tracksUpdated: 0, likesUpdated: 0);

  // --- Offline Downloads ---

  @override
  Future<int> enqueueDownload(int dz) async {
    final existingTrack = await _db.getTrackByDeezerId(dz);
    if (existingTrack != null) {
      final path = existingTrack.streamUrl.replaceFirst('file://', '');
      if (path.isNotEmpty && await File(path).exists()) {
        throw const AlreadyInLibraryException();
      }
    }

    for (final j in _jobs) {
      if (j.deezerId == dz &&
          (j.status == 'queued' || j.status == 'active')) {
        return j.id;
      }
    }

    final jobId = _nextJobId++;
    _upsertJob(
      DownloadJob(
        id: jobId,
        deezerId: dz,
        videoId: '',
        status: 'queued',
        progress: 0,
        error: '',
      ),
    );

    unawaited(_runDownloadJob(jobId, dz));
    return jobId;
  }

  @override
  Future<List<DownloadJob>> fetchDownloadJobs() async =>
      List<DownloadJob>.unmodifiable(_jobs);

  void _upsertJob(DownloadJob job) {
    final idx = _jobs.indexWhere((j) => j.id == job.id);
    if (idx >= 0) {
      _jobs[idx] = job;
    } else {
      _jobs.insert(0, job);
      if (_jobs.length > 50) _jobs.removeLast();
    }
  }

  Future<void> _runDownloadJob(int jobId, int dz) async {
    final yt = YoutubeExplode();
    try {
      _upsertJob(
        DownloadJob(
          id: jobId,
          deezerId: dz,
          videoId: '',
          status: 'active',
          progress: 5,
          error: '',
        ),
      );

      final hit = await _deezer.fetchTrack(dz);
      var videoId = await _db.getCachedMatch(dz);
      if (videoId == null || videoId.isEmpty) {
        final matched = await _matchYoutubeVideo(yt, hit);
        if (matched == null) {
          throw const MusicApiException('full track not found');
        }
        videoId = matched.videoId;
        await _db.saveMatch(dz, videoId, matched.score);
      }

      final streamInfo =
          await _streamResolver.resolveAudio(videoId, ytFallback: yt);
      final appDir = await getApplicationDocumentsDirectory();
      final musicDir = Directory(p.join(appDir.path, 'music'));
      final coversDir = Directory(p.join(appDir.path, 'covers'));
      await musicDir.create(recursive: true);
      await coversDir.create(recursive: true);

      final ext = streamInfo.ext;
      final tmpFile = File(p.join(musicDir.path, '.tmp-$jobId-$videoId.$ext'));
      final finalFile = File(p.join(musicDir.path, '$videoId.$ext'));

      final dlClient = _clientFactory();
      final sink = tmpFile.openWrite();
      try {
        final req = http.Request('GET', Uri.parse(streamInfo.url))
          ..headers['User-Agent'] = streamInfo.userAgent;
        final res =
            await dlClient.send(req).timeout(const Duration(seconds: 30));
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw MusicApiException(
            'Audio download HTTP ${res.statusCode}',
            statusCode: res.statusCode,
          );
        }
        final totalBytes = res.contentLength ?? streamInfo.contentLength;
        var received = 0;
        await for (final chunk in res.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (totalBytes > 0) {
            final pct =
                (10 + (received / totalBytes) * 84).round().clamp(10, 94);
            _upsertJob(
              DownloadJob(
                id: jobId,
                deezerId: dz,
                videoId: videoId,
                status: 'active',
                progress: pct,
                error: '',
              ),
            );
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
        dlClient.close();
      }

      if (await finalFile.exists()) await finalFile.delete();
      await tmpFile.rename(finalFile.path);

      // Best-effort offline cover download
      var coverPath = '';
      if (hit.cover.isNotEmpty) {
        final c = _clientFactory();
        try {
          final imgRes = await c
              .get(Uri.parse(hit.cover))
              .timeout(const Duration(seconds: 12));
          if (imgRes.statusCode >= 200 &&
              imgRes.statusCode < 300 &&
              imgRes.bodyBytes.isNotEmpty) {
            final cf = File(p.join(coversDir.path, '$videoId.jpg'));
            await cf.writeAsBytes(imgRes.bodyBytes);
            coverPath = cf.path;
          }
        } catch (_) {
          // Non-fatal: remote cover URL still stored.
        } finally {
          c.close();
        }
      }

      final dbId = await _db.upsertTrack(
        title: hit.title,
        artist: hit.artist,
        album: hit.album,
        duration: hit.duration,
        videoId: videoId,
        filePath: finalFile.path,
        coverPath: coverPath,
        coverUrl: hit.cover,
        deezerId: dz,
      );

      // Best-effort offline lyrics prefetch under both dz-<dz> and db-<id>
      unawaited(_prefetchLyrics(hit, dbId));

      _upsertJob(
        DownloadJob(
          id: jobId,
          deezerId: dz,
          videoId: videoId,
          status: 'done',
          progress: 100,
          error: '',
        ),
      );
    } catch (e) {
      _upsertJob(
        DownloadJob(
          id: jobId,
          deezerId: dz,
          videoId: '',
          status: 'error',
          progress: 0,
          error: e.toString(),
        ),
      );
    } finally {
      yt.close();
    }
  }

  Future<void> _prefetchLyrics(SearchHit hit, int dbId) async {
    try {
      final raw = await fetchLrclibRaw(
        artist: hit.artist,
        title: hit.title,
        album: hit.album,
        durationSecs: hit.duration,
        clientFactory: _clientFactory,
      );
      await _db.saveLyrics(
        key: 'dz-${hit.dz}',
        lrc: raw.syncedRaw,
        plain: raw.plainRaw,
        instrumental: raw.instrumental,
      );
      await _db.saveLyrics(
        key: 'db-$dbId',
        lrc: raw.syncedRaw,
        plain: raw.plainRaw,
        instrumental: raw.instrumental,
      );
    } catch (_) {
      // Best-effort prefetch.
    }
  }

  // --- Time-Synced Lyrics (Offline SQLite cache + LRCLIB) ---

  @override
  Future<LyricsResponse> fetchLyrics(Song song) async {
    final dz = song.deezerId ?? dzOf(song);
    final dzKey = dz != null ? 'dz-$dz' : null;

    // 1. Offline SQLite cache first (exact key, then dz twin)
    for (final cand in [song.id, if (dzKey != null && dzKey != song.id) dzKey]) {
      final cached = await _db.getCachedLyrics(cand);
      if (cached != null) {
        if (cached.instrumental) {
          return LyricsResponse(
            instrumental: true,
            offsetMs: cached.offsetMs,
            fromCache: true,
          );
        }
        final synced = cached.lrc != null ? parseLrc(cached.lrc!) : null;
        return LyricsResponse(
          synced: synced != null && synced.isNotEmpty ? synced : null,
          plain: cached.plain,
          instrumental: false,
          offsetMs: cached.offsetMs,
          fromCache: true,
        );
      }
    }

    // 2. Fetch live from LRCLIB
    try {
      final raw = await fetchLrclibRaw(
        artist: song.artist,
        title: song.title,
        album: song.album,
        durationSecs: song.duration,
        clientFactory: _clientFactory,
      );
      await _db.saveLyrics(
        key: song.id,
        lrc: raw.syncedRaw,
        plain: raw.plainRaw,
        instrumental: raw.instrumental,
      );
      if (dzKey != null && dzKey != song.id) {
        await _db.saveLyrics(
          key: dzKey,
          lrc: raw.syncedRaw,
          plain: raw.plainRaw,
          instrumental: raw.instrumental,
        );
      }

      final offset = (await _db.getCachedLyrics(song.id))?.offsetMs ?? 0;
      if (raw.instrumental) {
        return LyricsResponse(
          instrumental: true,
          offsetMs: offset,
          fromCache: false,
        );
      }
      final synced = raw.syncedRaw != null ? parseLrc(raw.syncedRaw!) : null;
      return LyricsResponse(
        synced: synced != null && synced.isNotEmpty ? synced : null,
        plain: raw.plainRaw,
        instrumental: false,
        offsetMs: offset,
        fromCache: false,
      );
    } on LrclibFetchError catch (err) {
      if (err == LrclibFetchError.notFound) {
        throw const MusicApiException('No lyrics found', statusCode: 404);
      }
      throw const MusicApiException(
        'Lyrics service unavailable — check your connection and retry.',
        statusCode: 502,
      );
    }
  }

  @override
  Future<int> setLyricOffset(String key, int offsetMs) =>
      _db.setLyricOffset(key, offsetMs);

  // --- Diagnostics ---

  @override
  Future<DownloaderStatus> fetchDownloader() async {
    return const DownloaderStatus(
      backend: 'on-device',
      binarySource: 'built-in Dart',
      path: 'youtube_explode_dart + Deezer + LRCLIB',
      version: '3.1.0',
      latestKnownVersion: '3.1.0',
      updateAvailable: false,
      lastCheckAt: 0,
      health: 'ok',
      lastError: '',
      ffmpeg: 'not required (direct m4a/aac streams)',
      jsRuntimes: [],
      jsRuntimeInUse: 'native Dart',
      jsRuntimeSetting: 'auto',
      ejsAvailable: true,
      ejsNote: 'Runs natively on-device — no external server required.',
    );
  }

  @override
  Future<DownloaderStatus> postDownloaderRecheck() => fetchDownloader();

  @override
  Future<DownloaderStatus> postDownloaderUpdate() async {
    final s = await fetchDownloader();
    return DownloaderStatus(
      backend: s.backend,
      binarySource: s.binarySource,
      path: s.path,
      version: s.version,
      latestKnownVersion: s.latestKnownVersion,
      updateAvailable: false,
      lastCheckAt: s.lastCheckAt,
      health: s.health,
      lastError: '',
      updateOutcome: 'On-device engine updates with the Songnest app.',
      ffmpeg: s.ffmpeg,
      jsRuntimes: s.jsRuntimes,
      jsRuntimeInUse: s.jsRuntimeInUse,
      jsRuntimeSetting: s.jsRuntimeSetting,
      ejsAvailable: s.ejsAvailable,
      ejsNote: s.ejsNote,
    );
  }

  @override
  Future<DownloaderStatus> postDownloaderRuntime(String setting) =>
      fetchDownloader();

  @override
  Future<bool> fetchCookiesStatus() async => false;

  @override
  Future<void> postCookies(String content) async {
    throw const MusicApiException(
      'Cookies are only used in Custom Server mode.',
    );
  }
}
