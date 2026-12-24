import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/music_models.dart';
import 'deezer_client.dart';

const _browserUa =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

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
  });

  final String playlistName;
  final String coverUrl;
  final String sourceUrl;
  final List<SpotifyPreviewItem> tracks;
  final bool truncated;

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
/// Spotify's public embed playlist page.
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
  var accessToken = '';
  final settings = pageProps?['state']?['settings'] as Map<String, dynamic>?;
  final session = settings?['session'] as Map<String, dynamic>?;
  if (session != null && session['accessToken'] is String) {
    accessToken = (session['accessToken'] as String).trim();
  }
  if (accessToken.isEmpty) {
    final tokenMatch = RegExp(r'"accessToken"\s*:\s*"([^"]+)"').firstMatch(html);
    if (tokenMatch != null) {
      accessToken = tokenMatch.group(1)?.trim() ?? '';
    }
  }

  return ParsedSpotifyEmbed(
    name: name,
    coverUrl: coverUrl,
    tracks: tracks,
    truncated: truncated,
    accessToken: accessToken,
  );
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
      var allTracks = parsed.tracks;
      var truncated = parsed.truncated;

      if (truncated && parsed.accessToken.isNotEmpty) {
        final paginated = await _fetchRemainingViaPathfinder(
          client: client,
          playlistId: playlistId,
          accessToken: parsed.accessToken,
          initialTracks: allTracks,
          onStatus: onStatus,
        );
        if (paginated != null) {
          allTracks = paginated.tracks;
          truncated = paginated.truncated;
        }
      }

      final name = (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : parsed.name;
      onStatus?.call('Matching ${allTracks.length} tracks...');
      final matched = await _matchAll(allTracks, onProgress: onProgress);
      return SpotifyPreviewResult(
        playlistName: name,
        coverUrl: parsed.coverUrl,
        sourceUrl: resolvedUrl,
        tracks: matched,
        truncated: truncated,
      );
    } finally {
      client.close();
    }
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
    const batchSize = 5;
    onProgress?.call(0, tracks.length, '');
    for (var start = 0; start < tracks.length; start += batchSize) {
      final end =
          (start + batchSize > tracks.length) ? tracks.length : start + batchSize;
      await Future.wait([
        for (var i = start; i < end; i++)
          _matchSingle(tracks[i]).then((item) {
            out[i] = item;
            completed++;
            onProgress?.call(completed, tracks.length, tracks[i].title);
          }),
      ]);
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

  Future<({List<SpotifyTrackInfo> tracks, bool truncated})?>
      _fetchRemainingViaPathfinder({
    required http.Client client,
    required String playlistId,
    required String accessToken,
    required List<SpotifyTrackInfo> initialTracks,
    void Function(String status)? onStatus,
  }) async {
    const pageLimit = 100;
    const maxTracks = 5000;
    const sha256Hash =
        '19ff1327c29e99c208c86d7a9d8f1929cfdf3d3202a0ff4253c821f1901aa94d';

    final out = <SpotifyTrackInfo>[...initialTracks];
    var offset = initialTracks.length;
    var totalCount = 0;

    try {
      while (out.length < maxTracks) {
        final variables = jsonEncode({
          'uri': 'spotify:playlist:$playlistId',
          'offset': offset,
          'limit': pageLimit,
          'enableWatchFeedEntrypoint': false,
        });
        final extensions = jsonEncode({
          'persistedQuery': {
            'version': 1,
            'sha256Hash': sha256Hash,
          },
        });
        final uri = Uri.https(
          'api-partner.spotify.com',
          '/pathfinder/v1/query',
          {
            'operationName': 'fetchPlaylist',
            'variables': variables,
            'extensions': extensions,
          },
        );
        final res = await client.get(
          uri,
          headers: {
            'User-Agent': _browserUa,
            'Authorization': 'Bearer $accessToken',
            'app-platform': 'WebPlayer',
          },
        ).timeout(const Duration(seconds: 12));

        if (res.statusCode < 200 || res.statusCode >= 300) {
          return out.length > initialTracks.length
              ? (tracks: out, truncated: true)
              : null;
        }

        final decoded = jsonDecode(res.body);
        if (decoded is! Map<String, dynamic>) break;
        final data = decoded['data'] as Map<String, dynamic>?;
        final playlistV2 = data?['playlistV2'] as Map<String, dynamic>?;
        final content = playlistV2?['content'] as Map<String, dynamic>?;
        if (content == null) break;

        totalCount = (content['totalCount'] as num?)?.toInt() ?? totalCount;
        final items = content['items'] as List<dynamic>?;
        if (items == null || items.isEmpty) {
          return (tracks: out, truncated: false);
        }

        var added = 0;
        for (final entry in items) {
          if (entry is! Map<String, dynamic>) continue;
          final itemV2 = entry['itemV2'] as Map<String, dynamic>?;
          final itemData = itemV2?['data'] as Map<String, dynamic>?;
          if (itemData == null) continue;
          final title = (itemData['name'] ?? '').toString().trim();
          if (title.isEmpty) continue;

          final artistsObj = itemData['artists'] as Map<String, dynamic>?;
          final artistItems = artistsObj?['items'] as List<dynamic>? ?? const [];
          final artistNames = <String>[];
          for (final a in artistItems) {
            if (a is Map<String, dynamic>) {
              final profile = a['profile'] as Map<String, dynamic>?;
              final name = (profile?['name'] ?? '').toString().trim();
              if (name.isNotEmpty) artistNames.add(name);
            }
          }
          final durObj = itemData['trackDuration'] as Map<String, dynamic>?;
          final durationMs = (durObj?['totalMilliseconds'] as num?)?.toInt() ?? 0;
          final trackUri = (itemData['uri'] ?? '').toString();

          out.add(
            SpotifyTrackInfo(
              title: title,
              artist: artistNames.join(', '),
              duration: (durationMs + 500) ~/ 1000,
              uri: trackUri,
            ),
          );
          added++;
        }

        if (totalCount > 0) {
          onStatus?.call('Fetching tracks (${out.length}/$totalCount)...');
        } else {
          onStatus?.call('Fetching tracks (${out.length})...');
        }

        offset += items.length;
        if (added == 0 || (totalCount > 0 && offset >= totalCount)) {
          return (tracks: out, truncated: false);
        }
      }
      return (tracks: out, truncated: totalCount > out.length);
    } catch (_) {
      return out.length > initialTracks.length
          ? (tracks: out, truncated: true)
          : null;
    }
  }
}
