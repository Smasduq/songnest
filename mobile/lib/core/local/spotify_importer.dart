import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/music_models.dart';
import 'deezer_client.dart';

const _browserUa =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// Maximum tracks fetched per public Spotify playlist URL via Pathfinder v2.
const int kMaxSpotifyImportTracks = 5000;

/// Verified Pathfinder v2 persisted-query hash for `fetchPlaylistContents`.
/// Automatically refreshed from Spotify's live `web-player.*.js` bundle if
/// Spotify ever rotates it.
String _cachedPlaylistContentsHash =
    '5c94045b048151be305a86df3e5c339309cbe07082e2f7975dbf14b055b06e6b';

class SpotifyTrackInfo {
  const SpotifyTrackInfo({
    required this.title,
    required this.artist,
    this.duration = 0,
    this.uri = '',
  });

  final String title;
  final String artist;

  /// Duration in seconds (0 if unknown).
  final int duration;
  final String uri;
}

class SpotifyMatchedTrack {
  const SpotifyMatchedTrack({
    required this.hit,
    required this.confidence,
  });

  final SearchHit hit;
  final int confidence;
}

class SpotifyPreviewItem {
  const SpotifyPreviewItem({
    required this.spotify,
    this.match,
  });

  final SpotifyTrackInfo spotify;
  final SpotifyMatchedTrack? match;
}

class SpotifyPreviewResult {
  const SpotifyPreviewResult({
    required this.playlistName,
    required this.coverUrl,
    required this.sourceUrl,
    required this.tracks,
    required this.truncated,
    this.totalInPlaylist,
  });

  final String playlistName;
  final String coverUrl;
  final String sourceUrl;
  final List<SpotifyPreviewItem> tracks;
  final bool truncated;
  final int? totalInPlaylist;

  int get totalTracks => tracks.length;
  int get matchedCount => tracks.where((t) => t.match != null).length;
}

/// Extract a Spotify playlist ID from `https://open.spotify.com/playlist/<id>`
/// or `spotify:playlist:<id>`.
String? extractSpotifyPlaylistId(String input) {
  final trimmed = input.trim();
  if (trimmed.startsWith('spotify:playlist:')) {
    final rest = trimmed.substring('spotify:playlist:'.length);
    final match = RegExp(r'^[A-Za-z0-9]+').firstMatch(rest);
    if (match != null && match.group(0)!.isNotEmpty) {
      return match.group(0);
    }
  }
  final idx = trimmed.indexOf('/playlist/');
  if (idx >= 0) {
    final rest = trimmed.substring(idx + '/playlist/'.length);
    final match = RegExp(r'^[A-Za-z0-9]+').firstMatch(rest);
    if (match != null && match.group(0)!.isNotEmpty) {
      return match.group(0);
    }
  }
  return null;
}

class ParsedSpotifyEmbed {
  const ParsedSpotifyEmbed({
    required this.name,
    required this.coverUrl,
    required this.tracks,
    required this.truncated,
    this.accessToken = '',
  });

  final String name;
  final String coverUrl;
  final List<SpotifyTrackInfo> tracks;
  final bool truncated;
  final String accessToken;
}

/// Parse `<script id="__NEXT_DATA__" type="application/json">...</script>` from
/// Spotify's public embed playlist page, including its anonymous `accessToken`
/// used for paginating playlists with more than 100 tracks.
ParsedSpotifyEmbed parseSpotifyEmbedHtml(String html) {
  const marker = '<script id="__NEXT_DATA__" type="application/json">';
  final startIdx = html.indexOf(marker);
  if (startIdx < 0) {
    throw Exception('Spotify embed page did not include playlist data');
  }
  final jsonStart = startIdx + marker.length;
  final jsonEnd = html.indexOf('</script>', jsonStart);
  if (jsonEnd < 0) {
    throw Exception('Malformed Spotify playlist data');
  }
  final root = jsonDecode(html.substring(jsonStart, jsonEnd));
  if (root is! Map<String, dynamic>) {
    throw Exception('Unexpected Spotify payload');
  }
  final props = root['props'] as Map<String, dynamic>?;
  final pageProps = props?['pageProps'] as Map<String, dynamic>?;
  final state = pageProps?['state'] as Map<String, dynamic>?;
  final data = state?['data'] as Map<String, dynamic>?;
  final entity = data?['entity'] as Map<String, dynamic>?;
  if (entity == null) {
    throw Exception('Playlist entity missing from Spotify embed');
  }

  var accessToken = '';
  final settings = state?['settings'] as Map<String, dynamic>?;
  final session = settings?['session'] as Map<String, dynamic>?;
  if (session != null && session['accessToken'] is String) {
    accessToken = (session['accessToken'] as String).trim();
  }
  if (accessToken.isEmpty) {
    final tokenMatch =
        RegExp(r'"accessToken"\s*:\s*"([^"]+)"').firstMatch(html);
    if (tokenMatch != null) {
      accessToken = tokenMatch.group(1)?.trim() ?? '';
    }
  }

  final rawName = (entity['name'] ?? entity['title'] ?? 'Imported Playlist')
      .toString()
      .trim();
  final name = rawName.isEmpty ? 'Imported Playlist' : rawName;

  var coverUrl = '';
  final coverArt = entity['coverArt'] as Map<String, dynamic>?;
  final sources = coverArt?['sources'] as List<dynamic>?;
  if (sources != null && sources.isNotEmpty) {
    final first = sources.first;
    if (first is Map<String, dynamic>) {
      coverUrl = (first['url'] ?? '').toString();
    }
  }

  final trackList = entity['trackList'] as List<dynamic>?;
  if (trackList == null) {
    throw Exception('Playlist has no tracks or is private');
  }

  final truncated = trackList.length >= 100;
  final tracks = <SpotifyTrackInfo>[];
  for (final item in trackList) {
    if (item is! Map<String, dynamic>) continue;
    final title = (item['title'] ?? '').toString().trim();
    if (title.isEmpty) continue;
    final artist = (item['subtitle'] ?? '').toString().trim();
    final durationMs = (item['duration'] as num?)?.toInt() ?? 0;
    final uri = (item['uri'] ?? '').toString();
    tracks.add(
      SpotifyTrackInfo(
        title: title,
        artist: artist,
        duration: (durationMs + 500) ~/ 1000,
        uri: uri,
      ),
    );
  }
  return ParsedSpotifyEmbed(
    name: name,
    coverUrl: coverUrl,
    tracks: tracks,
    truncated: truncated,
    accessToken: accessToken,
  );
}

/// Parses a single Pathfinder v2 `fetchPlaylistContents` response page into
/// `(tracks, totalCount)`.
({List<SpotifyTrackInfo> tracks, int totalCount}) parsePathfinderPlaylistPage(
  Map<String, dynamic> json,
) {
  final data = json['data'] as Map<String, dynamic>?;
  final playlist = data?['playlistV2'] as Map<String, dynamic>?;
  final content = playlist?['content'] as Map<String, dynamic>?;
  if (content == null) return (tracks: const [], totalCount: 0);

  final totalCount = (content['totalCount'] as num?)?.toInt() ?? 0;
  final items = content['items'] as List<dynamic>? ?? const [];
  final tracks = <SpotifyTrackInfo>[];

  for (final raw in items) {
    if (raw is! Map<String, dynamic>) continue;
    final itemV2 = raw['itemV2'] as Map<String, dynamic>?;
    final trackData = itemV2?['data'] as Map<String, dynamic>?;
    if (trackData == null) continue;
    final title = (trackData['name'] ?? '').toString().trim();
    if (title.isEmpty) continue;

    final artistsMap = trackData['artists'] as Map<String, dynamic>?;
    final artistItems = artistsMap?['items'] as List<dynamic>? ?? const [];
    final artistNames = <String>[];
    for (final a in artistItems) {
      if (a is! Map<String, dynamic>) continue;
      final profile = a['profile'] as Map<String, dynamic>?;
      final n = (profile?['name'] ?? '').toString().trim();
      if (n.isNotEmpty) artistNames.add(n);
    }

    final durMap = trackData['trackDuration'] as Map<String, dynamic>?;
    final durationMs = (durMap?['totalMilliseconds'] as num?)?.toInt() ?? 0;
    final uri = (trackData['uri'] ?? '').toString();

    tracks.add(
      SpotifyTrackInfo(
        title: title,
        artist: artistNames.join(', '),
        duration: (durationMs + 500) ~/ 1000,
        uri: uri,
      ),
    );
  }
  return (tracks: tracks, totalCount: totalCount);
}

List<String> _splitCsvLine(String line) {
  final out = <String>[];
  final cur = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
        cur.write('"');
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch == ',' && !inQuotes) {
      out.add(cur.toString().trim());
      cur.clear();
    } else {
      cur.write(ch);
    }
  }
  out.add(cur.toString().trim());
  return out;
}

/// Parse Exportify/Spotlistr CSV or plain-text `Artist - Title` lines.
List<SpotifyTrackInfo> parseCsvOrTextTracks(String input) {
  final lines = input
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.isEmpty) return const [];

  final firstCols =
      _splitCsvLine(lines.first).map((c) => c.toLowerCase()).toList();
  final titleIdx = firstCols.indexWhere(
    (c) => c == 'track name' || c == 'title' || c == 'track' || c == 'song',
  );
  final artistIdx = firstCols.indexWhere(
    (c) =>
        c == 'artist name(s)' ||
        c == 'artist name' ||
        c == 'artist' ||
        c == 'artists',
  );
  final durMsIdx = firstCols.indexWhere(
    (c) => c == 'duration (ms)' || c == 'duration_ms',
  );
  final uriIdx = firstCols.indexWhere(
    (c) => c == 'track uri' || c == 'uri' || c == 'spotify uri',
  );

  if (titleIdx >= 0 && artistIdx >= 0) {
    final tracks = <SpotifyTrackInfo>[];
    for (final line in lines.skip(1)) {
      final cols = _splitCsvLine(line);
      final title = titleIdx < cols.length ? cols[titleIdx] : '';
      if (title.isEmpty) continue;
      final artist = (artistIdx < cols.length ? cols[artistIdx] : '')
          .replaceAll(';', ', ');
      final durMs = durMsIdx >= 0 && durMsIdx < cols.length
          ? int.tryParse(cols[durMsIdx]) ?? 0
          : 0;
      final uri = uriIdx >= 0 && uriIdx < cols.length ? cols[uriIdx] : '';
      tracks.add(
        SpotifyTrackInfo(
          title: title,
          artist: artist,
          duration: (durMs + 500) ~/ 1000,
          uri: uri,
        ),
      );
    }
    return tracks;
  }

  return lines.map((line) {
    final sep = line.indexOf(' - ');
    if (sep >= 0) {
      return SpotifyTrackInfo(
        artist: line.substring(0, sep).trim(),
        title: line.substring(sep + 3).trim(),
      );
    }
    return SpotifyTrackInfo(title: line, artist: '');
  }).toList();
}

const _fillerWords = {
  'official',
  'audio',
  'video',
  'music',
  'lyrics',
  'lyric',
  'visualizer',
  'topic',
  'vevo',
  'records',
  'entertainment',
};

List<String> _wordTokens(String s) {
  return s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !_fillerWords.contains(w))
      .toList();
}

String _cleanTitleForSearch(String title) {
  final stripped = title
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
  return stripped.split(' - ').first.trim();
}

double _tokenOverlapRatio(List<String> a, List<String> b) {
  if (a.isEmpty || b.isEmpty) return 0.0;
  final bSet = b.toSet();
  final hits = a.where(bSet.contains).length;
  return hits / a.length;
}

int scoreDeezerCandidate(SpotifyTrackInfo sp, SearchHit dz) {
  final spTitle = _wordTokens(sp.title);
  final spClean = _wordTokens(_cleanTitleForSearch(sp.title));
  final dzTitle = _wordTokens(dz.title);

  final titleRatio = _tokenOverlapRatio(spTitle, dzTitle) >
          _tokenOverlapRatio(spClean, dzTitle)
      ? _tokenOverlapRatio(spTitle, dzTitle)
      : _tokenOverlapRatio(spClean, dzTitle);
  var score = (titleRatio * 55).round();

  if (spClean.isNotEmpty &&
      spClean.length == dzTitle.length &&
      List.generate(spClean.length, (i) => spClean[i] == dzTitle[i])
          .every((eq) => eq)) {
    score += 15;
  }

  if (sp.artist.trim().isNotEmpty) {
    final spArtist = _wordTokens(sp.artist);
    final dzArtist = _wordTokens(dz.artist);
    score += (_tokenOverlapRatio(spArtist, dzArtist) * 35).round();
  } else {
    score += 15;
  }

  if (sp.duration > 0 && dz.duration > 0) {
    final diff = (sp.duration - dz.duration).abs();
    if (diff <= 3) {
      score += 20;
    } else if (diff <= 10) {
      score += 10;
    } else if (diff > 30) {
      score -= 20;
    }
  }
  return score;
}

typedef SpotifyProgressCallback = void Function(
  int completed,
  int total,
  String currentTrack,
);

class SpotifyImporter {
  SpotifyImporter({
    required this.deezer,
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final DeezerClient deezer;
  final http.Client Function() _clientFactory;

  Future<SpotifyPreviewResult> previewFromUrl(
    String url, {
    String? customName,
    void Function(String status)? onStatus,
    SpotifyProgressCallback? onProgress,
  }) async {
    var resolvedUrl = url.trim();
    var playlistId = extractSpotifyPlaylistId(resolvedUrl);

    final client = _clientFactory();
    try {
      onStatus?.call('Fetching Spotify playlist...');
      if (playlistId == null && resolvedUrl.contains('spotify.link/')) {
        final req = http.Request('GET', Uri.parse(resolvedUrl))
          ..headers['User-Agent'] = _browserUa;
        final streamed =
            await client.send(req).timeout(const Duration(seconds: 8));
        await streamed.stream.drain<void>();
        resolvedUrl = streamed.request?.url.toString() ?? resolvedUrl;
        playlistId = extractSpotifyPlaylistId(resolvedUrl);
      }
      if (playlistId == null) {
        throw Exception(
          'Invalid Spotify playlist URL (expected open.spotify.com/playlist/...)',
        );
      }
      final embedUrl = 'https://open.spotify.com/embed/playlist/$playlistId';
      final res = await client
          .get(Uri.parse(embedUrl), headers: {'User-Agent': _browserUa})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Spotify returned HTTP ${res.statusCode}');
      }
      final parsed = parseSpotifyEmbedHtml(res.body);
      final name = (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : parsed.name;

      var allTracks = List<SpotifyTrackInfo>.from(parsed.tracks);
      var truncated = parsed.truncated;
      int? totalInPlaylist;

      // Expand past Spotify embed's 100-track cap using Pathfinder v2 pagination
      // with the embed page's anonymous bearer token (up to 5,000 tracks).
      if (parsed.truncated && parsed.accessToken.isNotEmpty) {
        final expanded = await _fetchRemainingPathfinderTracks(
          client: client,
          playlistId: playlistId,
          accessToken: parsed.accessToken,
          initialTracks: allTracks,
          onStatus: onStatus,
        );
        allTracks = expanded.tracks;
        totalInPlaylist = expanded.totalCount;
        truncated = expanded.truncated;
      }

      onStatus?.call('Matching ${allTracks.length} tracks...');
      final matched = await _matchAll(allTracks, onProgress: onProgress);
      return SpotifyPreviewResult(
        playlistName: name,
        coverUrl: parsed.coverUrl,
        sourceUrl: resolvedUrl,
        tracks: matched,
        truncated: truncated,
        totalInPlaylist: totalInPlaylist,
      );
    } finally {
      client.close();
    }
  }

  Future<({List<SpotifyTrackInfo> tracks, int? totalCount, bool truncated})>
      _fetchRemainingPathfinderTracks({
    required http.Client client,
    required String playlistId,
    required String accessToken,
    required List<SpotifyTrackInfo> initialTracks,
    void Function(String status)? onStatus,
  }) async {
    final out = <SpotifyTrackInfo>[...initialTracks];
    final seen = <String>{
      for (final t in initialTracks)
        t.uri.isNotEmpty
            ? t.uri
            : '${t.title.toLowerCase()}|${t.artist.toLowerCase()}',
    };

    var offset = initialTracks.length;
    const pageLimit = 100;
    int? totalCount;
    var hashRefreshed = false;

    while (out.length < kMaxSpotifyImportTracks) {
      onStatus?.call(
        totalCount != null && totalCount > 0
            ? 'Loading tracks ${out.length} / ${totalCount > kMaxSpotifyImportTracks ? kMaxSpotifyImportTracks : totalCount}...'
            : 'Loading tracks past 100 (${out.length} loaded)...',
      );

      final res = await _queryPathfinderPage(
        client: client,
        playlistId: playlistId,
        accessToken: accessToken,
        offset: offset,
        limit: pageLimit,
        sha256Hash: _cachedPlaylistContentsHash,
      );
      if (res == null) {
        return (
          tracks: out,
          totalCount: totalCount,
          truncated: true,
        );
      }

      if (res.persistedQueryNotFound) {
        if (hashRefreshed) {
          return (tracks: out, totalCount: totalCount, truncated: true);
        }
        hashRefreshed = true;
        final freshHash =
            await _discoverPlaylistContentsHash(client, playlistId);
        if (freshHash == null) {
          return (tracks: out, totalCount: totalCount, truncated: true);
        }
        _cachedPlaylistContentsHash = freshHash;
        continue;
      }

      if (res.totalCount > 0) {
        totalCount = res.totalCount;
      }
      if (res.tracks.isEmpty) break;

      for (final t in res.tracks) {
        if (out.length >= kMaxSpotifyImportTracks) break;
        final key = t.uri.isNotEmpty
            ? t.uri
            : '${t.title.toLowerCase()}|${t.artist.toLowerCase()}';
        if (seen.add(key)) {
          out.add(t);
        }
      }

      offset += res.tracks.length;
      if (totalCount != null && offset >= totalCount) break;
      if (res.tracks.length < pageLimit) break;
    }

    final stillTruncated = totalCount != null && totalCount > out.length;
    return (
      tracks: out,
      totalCount: totalCount,
      truncated: stillTruncated,
    );
  }

  Future<
      ({
        List<SpotifyTrackInfo> tracks,
        int totalCount,
        bool persistedQueryNotFound,
      })?> _queryPathfinderPage({
    required http.Client client,
    required String playlistId,
    required String accessToken,
    required int offset,
    required int limit,
    required String sha256Hash,
  }) async {
    try {
      final res = await client
          .post(
            Uri.parse('https://api-partner.spotify.com/pathfinder/v2/query'),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'application/json',
              'User-Agent': _browserUa,
              'app-platform': 'WebPlayer',
            },
            body: jsonEncode({
              'operationName': 'fetchPlaylistContents',
              'variables': {
                'uri': 'spotify:playlist:$playlistId',
                'offset': offset,
                'limit': limit,
                'enableWatchFeedEntrypoint': false,
              },
              'extensions': {
                'persistedQuery': {
                  'version': 1,
                  'sha256Hash': sha256Hash,
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic>) return null;
      final errors = body['errors'];
      if (errors is List &&
          errors.any((e) =>
              e is Map &&
              e['message'].toString().contains('PersistedQueryNotFound'))) {
        return (
          tracks: const <SpotifyTrackInfo>[],
          totalCount: 0,
          persistedQueryNotFound: true,
        );
      }
      final parsed = parsePathfinderPlaylistPage(body);
      return (
        tracks: parsed.tracks,
        totalCount: parsed.totalCount,
        persistedQueryNotFound: false,
      );
    } catch (_) {
      return null;
    }
  }

  /// Dynamically discovers the live `fetchPlaylistContents` persisted-query hash
  /// from Spotify's public web-player JS bundle if the cached hash ever rotates.
  Future<String?> _discoverPlaylistContentsHash(
    http.Client client,
    String playlistId,
  ) async {
    try {
      final pageRes = await client
          .get(
            Uri.parse('https://open.spotify.com/playlist/$playlistId'),
            headers: {'User-Agent': _browserUa},
          )
          .timeout(const Duration(seconds: 12));
      if (pageRes.statusCode < 200 || pageRes.statusCode >= 300) return null;
      final scripts = RegExp(
        r'https://open\.spotifycdn\.com/cdn/build/web-player/[^"]+\.js',
      ).allMatches(pageRes.body).map((m) => m.group(0)!).toSet();

      for (final scriptUrl in scripts.take(6)) {
        final sr = await client
            .get(Uri.parse(scriptUrl), headers: {'User-Agent': _browserUa})
            .timeout(const Duration(seconds: 12));
        final m = RegExp(
          r'"fetchPlaylistContents","query","([a-f0-9]{64})"',
        ).firstMatch(sr.body);
        if (m != null) return m.group(1);
      }
    } catch (_) {}
    return null;
  }

  Future<SpotifyPreviewResult> previewFromCsv(
    String csvOrText, {
    String? customName,
    void Function(String status)? onStatus,
    SpotifyProgressCallback? onProgress,
  }) async {
    final tracks = parseCsvOrTextTracks(csvOrText);
    if (tracks.isEmpty) {
      throw Exception('No tracks found in CSV or text input');
    }
    final name = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : 'Imported Playlist';
    onStatus?.call('Matching ${tracks.length} tracks...');
    final matched = await _matchAll(tracks, onProgress: onProgress);
    return SpotifyPreviewResult(
      playlistName: name,
      coverUrl: '',
      sourceUrl: '',
      tracks: matched,
      truncated: false,
    );
  }

  Future<List<SpotifyPreviewItem>> _matchAll(
    List<SpotifyTrackInfo> tracks, {
    SpotifyProgressCallback? onProgress,
  }) async {
    final out = List<SpotifyPreviewItem?>.filled(tracks.length, null);
    var completed = 0;
    const batchSize = 6;
    onProgress?.call(0, tracks.length, '');
    for (var start = 0; start < tracks.length; start += batchSize) {
      final end = (start + batchSize > tracks.length)
          ? tracks.length
          : start + batchSize;
      await Future.wait([
        for (var i = start; i < end; i++)
          _matchSingle(tracks[i]).then((item) {
            out[i] = item;
            completed++;
            onProgress?.call(completed, tracks.length, tracks[i].title);
          }),
      ]);
      // Gentle pacing on very large playlists (>150 tracks) to avoid Deezer 429s
      if (tracks.length > 150 && end < tracks.length) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    return out.whereType<SpotifyPreviewItem>().toList();
  }

  Future<SpotifyPreviewItem> _matchSingle(SpotifyTrackInfo sp) async {
    final primaryArtist = sp.artist.split(',').first.trim();
    final queries = [
      primaryArtist.isEmpty ? sp.title : '$primaryArtist ${sp.title}',
      primaryArtist.isEmpty
          ? _cleanTitleForSearch(sp.title)
          : '$primaryArtist ${_cleanTitleForSearch(sp.title)}',
    ];

    int? bestScore;
    SearchHit? bestHit;
    for (final q in queries) {
      final trimmed = q.trim();
      if (trimmed.isEmpty) continue;
      List<SearchHit> hits;
      try {
        hits = await deezer.searchSongs(trimmed);
      } catch (_) {
        continue;
      }
      for (final cand in hits.take(5)) {
        final s = scoreDeezerCandidate(sp, cand);
        if (bestScore == null || s > bestScore) {
          bestScore = s;
          bestHit = cand;
        }
      }
      if (bestScore != null && bestScore >= 70) break;
    }

    if (bestHit != null && bestScore != null && bestScore >= 35) {
      return SpotifyPreviewItem(
        spotify: sp,
        match: SpotifyMatchedTrack(
          hit: bestHit,
          confidence: bestScore.clamp(0, 100),
        ),
      );
    }
    return SpotifyPreviewItem(spotify: sp);
  }
}
