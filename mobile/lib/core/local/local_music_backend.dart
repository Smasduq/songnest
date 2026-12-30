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
    Future<Directory> Function()? documentsDirProvider,
  })  : _db = db ?? LocalMusicDatabase(),
        _deezer = deezer ?? DeezerClient(clientFactory: clientFactory),
        _streamResolver = streamResolver ??
            InnerTubeStreamResolver(clientFactory: clientFactory),
        _clientFactory = clientFactory ?? http.Client.new,
        _documentsDirProvider =
            documentsDirProvider ?? getApplicationDocumentsDirectory;

  static const int _kDownloadChunkBytes = 512 * 1024;
  static const int _kMaxCandidates = 5;

  final LocalMusicDatabase _db;
  final DeezerClient _deezer;
  final InnerTubeStreamResolver _streamResolver;
  final http.Client Function() _clientFactory;
  final Future<Directory> Function() _documentsDirProvider;

  final Map<String,
      ({String url, String userAgent, bool isHls, DateTime expiresAt})>
      _urlCache = {};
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
      ytDlp: 'InnerTube (VISIONOS/IOS/ANDROID + HLS)',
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

    // 3. Match YouTube video ID (try cached match first, then top ranked candidates).
    final yt = YoutubeExplode();
    try {
      final previousCachedId = await _db.getCachedMatch(dz);
      if (fresh && previousCachedId != null && previousCachedId.isNotEmpty) {
        _urlCache.remove(previousCachedId);
      }

      final cachedId = fresh ? null : previousCachedId;
      if (cachedId != null && cachedId.isNotEmpty) {
        final cached = _urlCache[cachedId];
        if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
          return _songFromHit(hit, cached.url, userAgent: cached.userAgent);
        }
        try {
          final streamInfo =
              await _streamResolver.resolveAudio(cachedId, ytFallback: yt);
          _urlCache[cachedId] = (
            url: streamInfo.url,
            userAgent: streamInfo.userAgent,
            isHls: streamInfo.isHls,
            expiresAt: DateTime.now().add(const Duration(minutes: 45)),
          );
          return _songFromHit(
            hit,
            streamInfo.url,
            userAgent: streamInfo.userAgent,
          );
        } catch (_) {
          // Stale or unavailable cached video: invalidate and fall back to search.
          _urlCache.remove(cachedId);
          await _db.deleteMatch(dz);
        }
      }

      final candidates = await _matchYoutubeCandidates(yt, hit);
      if (candidates.isEmpty &&
          (previousCachedId == null || previousCachedId.isEmpty)) {
        throw const MusicApiException(
          'full track not found — try another song',
          statusCode: 404,
        );
      }

      // On fresh retries, try other ranked candidates first, keeping the
      // previously cached videoId as a final fallback in case it was merely an
      // expired stream URL.
      final ordered = <({String videoId, int score})>[
        for (final c in candidates)
          if (c.videoId != previousCachedId) c,
        if (fresh && previousCachedId != null && previousCachedId.isNotEmpty)
          (videoId: previousCachedId, score: 0),
      ];

      Object? lastError;
      for (final cand in ordered) {
        try {
          final streamInfo = await _streamResolver.resolveAudio(
            cand.videoId,
            ytFallback: yt,
          );
          await _db.saveMatch(dz, cand.videoId, cand.score);
          _urlCache[cand.videoId] = (
            url: streamInfo.url,
            userAgent: streamInfo.userAgent,
            isHls: streamInfo.isHls,
            expiresAt: DateTime.now().add(const Duration(minutes: 45)),
          );
          return _songFromHit(
            hit,
            streamInfo.url,
            userAgent: streamInfo.userAgent,
          );
        } catch (e) {
          lastError = e;
        }
      }

      throw lastError is MusicApiException
          ? lastError
          : MusicApiException(
              'full track not found (${lastError ?? 'unavailable'})',
              statusCode: 404,
            );
    } finally {
      yt.close();
    }
  }

  Song _songFromHit(
    SearchHit hit,
    String streamUrl, {
    String userAgent = '',
  }) =>
      Song(
        id: 'dz-${hit.dz}',
        title: hit.title,
        artist: hit.artist,
        album: hit.album,
        duration: hit.duration,
        coverUrl: hit.cover,
        streamUrl: streamUrl,
        deezerId: hit.dz,
        streamHeaders:
            userAgent.isNotEmpty ? {'User-Agent': userAgent} : const {},
      );

  Future<List<({String videoId, int score})>> _matchYoutubeCandidates(
    YoutubeExplode yt,
    SearchHit hit, {
    int maxCandidates = _kMaxCandidates,
  }) async {
    final queries = [
      '${hit.artist} ${hit.title} official audio',
      '${hit.artist} ${hit.title}',
    ];

    final seen = <String>{};
    final candidates = <YouTubeSearchHit>[];

    // 1. Fast direct InnerTube /youtubei/v1/search (avoids HTML scraping limits).
    for (final q in queries) {
      try {
        final results = await _streamResolver.searchVideos(q, limit: 10);
        for (final v in results) {
          if (seen.add(v.videoId)) candidates.add(v);
        }
        if (candidates.length >= 6) break;
      } catch (_) {
        // Try next query.
      }
    }

    // 2. Fallback to youtube_explode_dart search if InnerTube search returned few hits.
    if (candidates.length < 3) {
      for (final q in queries) {
        try {
          final results = await yt.search
              .search(q)
              .timeout(const Duration(seconds: 15));
          for (final v in results.take(8)) {
            if (seen.add(v.id.value)) {
              candidates.add(
                YouTubeSearchHit(
                  videoId: v.id.value,
                  title: v.title,
                  author: v.author,
                  durationSecs: v.duration?.inSeconds,
                ),
              );
            }
          }
          if (candidates.length >= 6) break;
        } catch (_) {
          // Try next query.
        }
      }
    }
    if (candidates.isEmpty) return const [];

    final wantedTitle = hit.title.toLowerCase();
    final wantedArtist = hit.artist.toLowerCase();
    final titleTokens = _tokens(normalizeLyricTitle(hit.title));
    final artistTokens = _tokens(hit.artist);

    final scored = <({String videoId, int score})>[];

    for (final v in candidates) {
      final vTitle = v.title.toLowerCase();
      final vAuthor = v.author.toLowerCase();
      var score = 0;

      // Duration scoring
      final durSecs = v.durationSecs;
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

      scored.add((videoId: v.videoId, score: score));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(maxCandidates).toList();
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
        duration: song.duration,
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

  /// Downloads a resolved audio stream to [musicDir] using bounded 512 KB
  /// HTTP `Range` chunks (avoiding YouTube's plain-GET throttling and stalls),
  /// with `&range=` query fallback, HLS audio segment download support,
  /// per-chunk retry/resume, and multi-client re-resolution if a client returns
  /// HTTP 403/410.
  Future<({File file, String ext})> downloadAudioToDir({
    required int jobId,
    required int dz,
    required String videoId,
    required Directory musicDir,
    YoutubeExplode? ytFallback,
  }) async {
    final excludedClients = <String>{};
    var streamInfo = await _streamResolver.resolveAudio(
      videoId,
      ytFallback: ytFallback,
      excludeClients: excludedClients,
    );

    if (streamInfo.isHls) {
      return _downloadHlsAudioToDir(
        jobId: jobId,
        dz: dz,
        videoId: videoId,
        musicDir: musicDir,
        streamInfo: streamInfo,
      );
    }

    var ext = streamInfo.ext;
    var tmpFile = File(p.join(musicDir.path, '.tmp-$jobId-$videoId.$ext'));
    if (await tmpFile.exists()) await tmpFile.delete();

    final dlClient = _clientFactory();
    var sink = tmpFile.openWrite();
    var sinkClosed = false;
    var received = 0;
    var totalBytes = streamInfo.contentLength;
    var useRangeQueryParam = false;
    var clientFallbacks = 0;
    var chunkRetries = 0;

    Future<void> closeSink() async {
      if (!sinkClosed) {
        sinkClosed = true;
        await sink.flush();
        await sink.close();
      }
    }

    try {
      while (true) {
        final chunkEnd = totalBytes > 0
            ? (received + _kDownloadChunkBytes - 1 < totalBytes
                ? received + _kDownloadChunkBytes - 1
                : totalBytes - 1)
            : (received + _kDownloadChunkBytes - 1);

        final Uri reqUri;
        final http.Request req;
        if (useRangeQueryParam) {
          final sep = streamInfo.url.contains('?') ? '&' : '?';
          reqUri = Uri.parse('${streamInfo.url}${sep}range=$received-$chunkEnd');
          req = http.Request('GET', reqUri)
            ..headers['User-Agent'] = streamInfo.userAgent
            ..headers['Accept-Encoding'] = 'identity';
        } else {
          reqUri = Uri.parse(streamInfo.url);
          req = http.Request('GET', reqUri)
            ..headers['User-Agent'] = streamInfo.userAgent
            ..headers['Accept-Encoding'] = 'identity'
            ..headers['Range'] = 'bytes=$received-$chunkEnd';
        }

        http.StreamedResponse res;
        try {
          res = await dlClient.send(req).timeout(const Duration(seconds: 20));
        } on TimeoutException {
          if (chunkRetries < 2) {
            chunkRetries++;
            await Future<void>.delayed(Duration(milliseconds: 500 * chunkRetries));
            continue;
          }
          rethrow;
        } on SocketException {
          if (chunkRetries < 2) {
            chunkRetries++;
            await Future<void>.delayed(Duration(milliseconds: 500 * chunkRetries));
            continue;
          }
          rethrow;
        }

        if (res.statusCode == 416) {
          await res.stream.drain<void>();
          if (received > 0) break;
          throw const MusicApiException('Audio download HTTP 416', statusCode: 416);
        }

        if (res.statusCode == 403 || res.statusCode == 410) {
          await res.stream.drain<void>();
          // First retry with YouTube's &range= query parameter before switching clients.
          if (!useRangeQueryParam) {
            useRangeQueryParam = true;
            continue;
          }
          if (clientFallbacks < 3) {
            clientFallbacks++;
            if (streamInfo.clientName.isNotEmpty) {
              excludedClients.add(streamInfo.clientName);
            }
            useRangeQueryParam = false;
            final nextStream = await _streamResolver.resolveAudio(
              videoId,
              ytFallback: ytFallback,
              excludeClients: excludedClients,
            );
            if (nextStream.isHls) {
              await closeSink();
              if (await tmpFile.exists()) await tmpFile.delete();
              return await _downloadHlsAudioToDir(
                jobId: jobId,
                dz: dz,
                videoId: videoId,
                musicDir: musicDir,
                streamInfo: nextStream,
              );
            }
            // If container/length changed, restart from byte 0 cleanly.
            if (nextStream.ext != ext ||
                (nextStream.contentLength > 0 &&
                    totalBytes > 0 &&
                    nextStream.contentLength != totalBytes)) {
              await closeSink();
              if (await tmpFile.exists()) await tmpFile.delete();
              ext = nextStream.ext;
              tmpFile = File(p.join(musicDir.path, '.tmp-$jobId-$videoId.$ext'));
              sink = tmpFile.openWrite();
              sinkClosed = false;
              received = 0;
              totalBytes = nextStream.contentLength;
            }
            streamInfo = nextStream;
            continue;
          }
          throw MusicApiException(
            'Audio download HTTP ${res.statusCode}',
            statusCode: res.statusCode,
          );
        }

        if (res.statusCode < 200 || res.statusCode >= 300) {
          await res.stream.drain<void>();
          throw MusicApiException(
            'Audio download HTTP ${res.statusCode}',
            statusCode: res.statusCode,
          );
        }

        // Parse total length from Content-Range (`bytes 0-524287/3449447`).
        final parsedTotal = _parseContentRangeTotal(res.headers['content-range']);
        if (parsedTotal != null && parsedTotal > 0) {
          totalBytes = parsedTotal;
        } else if (totalBytes <= 0 &&
            res.statusCode == 200 &&
            (res.contentLength ?? 0) > 0) {
          totalBytes = res.contentLength!;
        }

        var chunkReceived = 0;
        try {
          await for (final chunk
              in res.stream.timeout(const Duration(seconds: 20))) {
            if (chunk.isEmpty) continue;
            sink.add(chunk);
            chunkReceived += chunk.length;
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
        } on TimeoutException {
          if (chunkRetries < 2) {
            chunkRetries++;
            continue;
          }
          rethrow;
        }

        chunkRetries = 0;

        if (chunkReceived == 0) break;
        if (totalBytes > 0 && received >= totalBytes) break;
        // Plain 200 (without &range=) delivered the whole body in one response.
        if (res.statusCode == 200 && !useRangeQueryParam) break;
      }

      await closeSink();
      if (received <= 0 || (totalBytes > 0 && received < totalBytes)) {
        throw MusicApiException(
          received <= 0
              ? 'Audio download returned empty file'
              : 'Audio download incomplete ($received/$totalBytes bytes)',
        );
      }

      final finalFile = File(p.join(musicDir.path, '$videoId.$ext'));
      if (await finalFile.exists()) await finalFile.delete();
      await tmpFile.rename(finalFile.path);
      return (file: finalFile, ext: ext);
    } catch (_) {
      try {
        await closeSink();
      } catch (_) {}
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      dlClient.close();
    }
  }

  /// Downloads an HLS audio-only `.m3u8` playlist segment-by-segment into a
  /// single playable offline audio file (`.aac` for ADTS or `.m4a` for fMP4).
  Future<({File file, String ext})> _downloadHlsAudioToDir({
    required int jobId,
    required int dz,
    required String videoId,
    required Directory musicDir,
    required ResolvedAudioStream streamInfo,
  }) async {
    final dlClient = _clientFactory();
    File? tmpFile;
    IOSink? sink;
    var sinkClosed = false;

    Future<void> closeSink() async {
      final activeSink = sink;
      if (activeSink != null && !sinkClosed) {
        sinkClosed = true;
        await activeSink.flush();
        await activeSink.close();
      }
    }

    try {
      final playlistRes = await dlClient
          .get(
            Uri.parse(streamInfo.url),
            headers: {'User-Agent': streamInfo.userAgent},
          )
          .timeout(const Duration(seconds: 15));
      if (playlistRes.statusCode < 200 || playlistRes.statusCode >= 300) {
        throw MusicApiException(
          'HLS playlist HTTP ${playlistRes.statusCode}',
          statusCode: playlistRes.statusCode,
        );
      }

      final playlistBody = playlistRes.body;
      final segments = InnerTubeStreamResolver.extractHlsSegmentUrls(
        playlistBody,
        streamInfo.url,
      );
      if (segments.isEmpty) {
        throw const MusicApiException('HLS playlist contained no audio segments');
      }

      final ext = playlistBody.contains('#EXT-X-MAP:') ? 'm4a' : 'aac';
      tmpFile = File(p.join(musicDir.path, '.tmp-$jobId-$videoId.$ext'));
      if (await tmpFile.exists()) await tmpFile.delete();
      sink = tmpFile.openWrite();

      var received = 0;
      for (var i = 0; i < segments.length; i++) {
        final segUrl = segments[i];
        http.Response? segRes;
        for (var attempt = 0; attempt < 3; attempt++) {
          try {
            final res = await dlClient
                .get(
                  Uri.parse(segUrl),
                  headers: {
                    'User-Agent': streamInfo.userAgent,
                    'Accept-Encoding': 'identity',
                  },
                )
                .timeout(const Duration(seconds: 20));
            if (res.statusCode >= 200 && res.statusCode < 300) {
              segRes = res;
              break;
            }
            if (attempt == 2) {
              throw MusicApiException(
                'HLS segment HTTP ${res.statusCode}',
                statusCode: res.statusCode,
              );
            }
          } on TimeoutException {
            if (attempt == 2) rethrow;
          } on SocketException {
            if (attempt == 2) rethrow;
          }
          await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
        }

        final bytes = segRes!.bodyBytes;
        if (bytes.isNotEmpty) {
          sink.add(bytes);
          received += bytes.length;
        }
        final pct =
            (10 + ((i + 1) / segments.length) * 84).round().clamp(10, 94);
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

      await closeSink();
      if (received <= 0) {
        throw const MusicApiException('HLS audio download returned empty file');
      }

      final finalFile = File(p.join(musicDir.path, '$videoId.$ext'));
      if (await finalFile.exists()) await finalFile.delete();
      await tmpFile.rename(finalFile.path);
      return (file: finalFile, ext: ext);
    } catch (_) {
      try {
        await closeSink();
      } catch (_) {}
      if (tmpFile != null && await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      dlClient.close();
    }
  }

  static int? _parseContentRangeTotal(String? header) {
    if (header == null || header.isEmpty) return null;
    final slash = header.lastIndexOf('/');
    if (slash < 0 || slash + 1 >= header.length) return null;
    final tail = header.substring(slash + 1).trim();
    if (tail == '*') return null;
    return int.tryParse(tail);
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
      final appDir = await _documentsDirProvider();
      final musicDir = Directory(p.join(appDir.path, 'music'));
      final coversDir = Directory(p.join(appDir.path, 'covers'));
      await musicDir.create(recursive: true);
      await coversDir.create(recursive: true);

      final cachedId = await _db.getCachedMatch(dz);
      File? finalFile;
      String? chosenVideoId;
      Object? lastError;

      // 1. Try cached match first.
      if (cachedId != null && cachedId.isNotEmpty) {
        try {
          final dl = await downloadAudioToDir(
            jobId: jobId,
            dz: dz,
            videoId: cachedId,
            musicDir: musicDir,
            ytFallback: yt,
          );
          finalFile = dl.file;
          chosenVideoId = cachedId;
        } catch (e) {
          lastError = e;
          _urlCache.remove(cachedId);
          await _db.deleteMatch(dz);
        }
      }

      // 2. Fall back to ranked YouTube search candidates.
      if (finalFile == null || chosenVideoId == null) {
        final candidates = await _matchYoutubeCandidates(yt, hit);
        if (candidates.isEmpty) {
          throw lastError ?? const MusicApiException('full track not found');
        }
        for (final cand in candidates) {
          if (cand.videoId == cachedId) continue;
          try {
            final dl = await downloadAudioToDir(
              jobId: jobId,
              dz: dz,
              videoId: cand.videoId,
              musicDir: musicDir,
              ytFallback: yt,
            );
            finalFile = dl.file;
            chosenVideoId = cand.videoId;
            await _db.saveMatch(dz, cand.videoId, cand.score);
            break;
          } catch (e) {
            lastError = e;
          }
        }
      }

      if (finalFile == null || chosenVideoId == null) {
        throw lastError ?? const MusicApiException('full track not found');
      }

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
            final cf = File(p.join(coversDir.path, '$chosenVideoId.jpg'));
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
        videoId: chosenVideoId,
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
          videoId: chosenVideoId,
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
  Future<LyricsResponse> fetchLyrics(Song song, {bool fresh = false}) async {
    final dz = song.deezerId ?? dzOf(song);
    final dzKey = dz != null ? 'dz-$dz' : null;

    if (fresh) {
      await _db.deleteLyrics(song.id);
      if (dzKey != null && dzKey != song.id) {
        await _db.deleteLyrics(dzKey);
      }
    }

    // 1. Offline SQLite cache first (exact key, then dz twin)
    if (!fresh) {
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
      path: 'InnerTube (VISIONOS/IOS/ANDROID + HLS) + Deezer + LRCLIB',
      version: '3.2.0',
      latestKnownVersion: '3.2.0',
      updateAvailable: false,
      lastCheckAt: 0,
      health: 'ok',
      lastError: '',
      ffmpeg: 'not required (direct m4a/aac/HLS streams)',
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
