import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/music_models.dart';
import 'music_backend.dart';

/// 409 from `/api/enqueue` meaning the track is already on disk — callers
/// treat this as success, not failure.
class AlreadyInLibraryException implements Exception {
  const AlreadyInLibraryException();

  @override
  String toString() => 'already in library';
}

class MusicApiException implements Exception {
  const MusicApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Song identity for likes: `"dz:<id>"` for Deezer tracks, `"db:<id>"` for library rows.
String? likeKeyFor(Song song) {
  if (song.id.startsWith('dz-')) return 'dz:${song.id.substring(3)}';
  if (song.id.startsWith('db-')) return 'db:${song.id.substring(3)}';
  return null;
}

/// Extract Deezer ID from a `dz-` prefixed song, else null.
int? dzOf(Song song) {
  if (!song.id.startsWith('dz-')) return null;
  return int.tryParse(song.id.substring(3));
}

/// Last line with `ms <= positionMs` via binary search. Returns `-1` when none yet.
int activeLyricIndex(List<LyricLine> lines, int positionMs) {
  var lo = 0;
  var hi = lines.length - 1;
  var ans = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (lines[mid].ms <= positionMs) {
      ans = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return ans;
}

/// Format seconds as `m:ss` (mirrors `formatTime` in `web/src/lib/api.ts`).
String formatTime(num totalSeconds) {
  if (!totalSeconds.isFinite || totalSeconds < 0) return '0:00';
  final secs = totalSeconds.floor();
  final m = secs ~/ 60;
  final s = secs % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// HTTP client for `crates/server` (local embedded `127.0.0.1:8787` or LAN URL).
/// Always closes `http.Client` in `try-finally` when creating per-request clients.
class MusicApiClient implements MusicBackend {
  MusicApiClient({
    required this.baseUrlProvider,
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final String Function() baseUrlProvider;
  final http.Client Function() _clientFactory;

  String get baseUrl =>
      baseUrlProvider().replaceAll(RegExp(r'/+$'), '');

  Future<T> _withClient<T>(Future<T> Function(http.Client client) fn) async {
    final client = _clientFactory();
    try {
      return await fn(client);
    } finally {
      client.close();
    }
  }

  @override
  Future<HealthStatus> fetchHealth() {
    return _withClient((client) async {
      final res = await client
          .get(Uri.parse('$baseUrl/api/health'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('health: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      return HealthStatus.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  @override
  Future<List<Song>> fetchLibrary() {
    return _withClient((client) async {
      final res = await client
          .get(Uri.parse('$baseUrl/api/library'))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('library: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final rows = jsonDecode(res.body) as List<dynamic>;
      return rows.whereType<Map<String, dynamic>>().map((t) {
        final coverUrlPath = t['cover_url'] as String? ?? '';
        final fallbackCover = t['cover'] as String? ?? '';
        final streamPath = t['stream'] as String? ?? '';
        final rawDz = (t['deezer_id'] as num?)?.toInt() ?? 0;
        return Song(
          id: 'db-${(t['id'] as num).toInt()}',
          title: t['title'] as String? ?? '',
          artist: t['artist'] as String? ?? '',
          album: t['album'] as String? ?? '',
          duration: (t['duration'] as num?)?.round() ?? 0,
          coverUrl:
              coverUrlPath.isNotEmpty ? '$baseUrl$coverUrlPath' : fallbackCover,
          streamUrl: streamPath.isNotEmpty ? '$baseUrl$streamPath' : '',
          deezerId: rawDz != 0 ? rawDz : null,
        );
      }).toList();
    });
  }

  @override
  Future<void> deleteTrack(int dbId) {
    return _withClient((client) async {
      final res = await client
          .delete(Uri.parse('$baseUrl/api/track/$dbId'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 404) {
        throw const MusicApiException('already gone', statusCode: 404);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('delete: ${res.statusCode}',
            statusCode: res.statusCode);
      }
    });
  }

  @override
  Future<List<SearchHit>> searchSongs(String query) {
    return _withClient((client) async {
      final uri = Uri.parse('$baseUrl/api/search')
          .replace(queryParameters: {'q': query});
      final res = await client.get(uri).timeout(const Duration(seconds: 20));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('search: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(SearchHit.fromJson)
          .toList();
    });
  }

  @override
  Future<List<SearchHit>> fetchAutocomplete(String query) {
    return _withClient((client) async {
      final uri = Uri.parse('$baseUrl/api/autocomplete')
          .replace(queryParameters: {'q': query});
      final res = await client.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('autocomplete: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(SearchHit.fromJson)
          .toList();
    });
  }

  @override
  Future<List<SearchHit>> fetchSuggestions() {
    return _withClient((client) async {
      final res = await client
          .get(Uri.parse('$baseUrl/api/suggest'))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('suggest: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(SearchHit.fromJson)
          .toList();
    });
  }

  @override
  Future<Song> resolveTrack(int dz, {bool fresh = false}) {
    return _withClient((client) async {
      final params = <String, String>{'dz': '$dz'};
      if (fresh) params['fresh'] = '1';
      final uri = Uri.parse('$baseUrl/api/resolve')
          .replace(queryParameters: params);
      final res = await client.get(uri).timeout(const Duration(seconds: 90));
      if (res.statusCode == 404) {
        throw const MusicApiException(
          'full track not found — try another song',
          statusCode: 404,
        );
      }
      if (res.statusCode == 503) {
        throw const MusicApiException(
          'source is cooling down — retry shortly',
          statusCode: 503,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('resolve: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final t = jsonDecode(res.body) as Map<String, dynamic>;
      final preview = t['preview'] == true;
      final videoId = t['video_id'] as String? ?? '';
      if (preview || videoId.isEmpty) {
        throw const MusicApiException(
          'full track not found — try another song',
        );
      }
      final resolvedDz = (t['dz'] as num).toInt();
      final streamPath = t['stream'] as String? ?? '';
      return Song(
        id: 'dz-$resolvedDz',
        title: t['title'] as String? ?? '',
        artist: t['artist'] as String? ?? '',
        album: t['album'] as String? ?? '',
        duration: (t['duration'] as num?)?.round() ?? 0,
        coverUrl: t['cover'] as String? ?? '',
        streamUrl: '$baseUrl$streamPath',
        deezerId: resolvedDz,
      );
    });
  }

  @override
  Future<List<LikedRow>> fetchLikedRows() {
    return _withClient((client) async {
      final res = await client
          .get(Uri.parse('$baseUrl/api/likes'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('likes: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(LikedRow.fromJson)
          .toList();
    });
  }

  @override
  Future<void> setLiked(Song song, bool liked) {
    final key = likeKeyFor(song);
    if (key == null) {
      throw const MusicApiException('unlikeable song');
    }
    return _withClient((client) async {
      if (liked) {
        final res = await client
            .post(
              Uri.parse('$baseUrl/api/like'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'key': key,
                'title': song.title,
                'artist': song.artist,
                'album': song.album,
                'cover': song.coverUrl,
              }),
            )
            .timeout(const Duration(seconds: 12));
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw MusicApiException('like: ${res.statusCode}',
              statusCode: res.statusCode);
        }
      } else {
        final uri = Uri.parse('$baseUrl/api/like')
            .replace(queryParameters: {'key': key});
        final res =
            await client.delete(uri).timeout(const Duration(seconds: 12));
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw MusicApiException('unlike: ${res.statusCode}',
              statusCode: res.statusCode);
        }
      }
    });
  }

  @override
  Future<({int tracksUpdated, int likesUpdated})> refreshArtists() {
    return _withClient((client) async {
      final res = await client
          .post(Uri.parse('$baseUrl/api/library/refresh-artists'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('refresh-artists: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (
        tracksUpdated: (body['tracks_updated'] as num?)?.toInt() ?? 0,
        likesUpdated: (body['likes_updated'] as num?)?.toInt() ?? 0,
      );
    });
  }

  @override
  Future<int> enqueueDownload(int dz) async {
    return _withClient((client) async {
      final uri = Uri.parse('$baseUrl/api/enqueue')
          .replace(queryParameters: {'dz': '$dz'});
      final res = await client.post(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode == 409) {
        final body = res.body.trim();
        if (body == 'already in library') {
          throw const AlreadyInLibraryException();
        }
        final jobs = await fetchDownloadJobs();
        for (final j in jobs) {
          if (j.deezerId == dz &&
              (j.status == 'queued' || j.status == 'active')) {
            return j.id;
          }
        }
        throw MusicApiException(
          body.isEmpty ? 'already downloaded or queued' : body,
          statusCode: 409,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('enqueue: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['job'] as num).toInt();
    });
  }

  @override
  Future<List<DownloadJob>> fetchDownloadJobs() {
    return _withClient((client) async {
      final res = await client
          .get(Uri.parse('$baseUrl/api/downloads'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('downloads: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final list = jsonDecode(res.body) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(DownloadJob.fromJson)
          .toList();
    });
  }

  @override
  Future<LyricsResponse> fetchLyrics(Song song, {bool fresh = false}) {
    return _withClient((client) async {
      final params = <String, String>{
        'key': song.id,
        'artist': song.artist,
        'title': song.title,
        'album': song.album,
        'duration': '${song.duration}',
        if (fresh) 'fresh': '1',
      };
      final dz = song.deezerId ?? dzOf(song);
      if (dz != null) params['dz'] = '$dz';

      final uri = Uri.parse('$baseUrl/api/lyrics')
          .replace(queryParameters: params);
      final res = await client.get(uri).timeout(const Duration(seconds: 20));
      if (res.statusCode == 404) {
        try {
          final body = jsonDecode(res.body);
          if (body is Map<String, dynamic> &&
              body['error'] == 'lyrics_not_found') {
            throw const MusicApiException('No lyrics found', statusCode: 404);
          }
        } catch (e) {
          if (e is MusicApiException) rethrow;
        }
        throw const MusicApiException(
          'lyrics endpoint missing on this server — update the app backend',
          statusCode: 404,
        );
      }
      if (res.statusCode == 502 || res.statusCode == 503) {
        throw MusicApiException(
          'lyrics service unavailable — retry later',
          statusCode: res.statusCode,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('lyrics: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      return LyricsResponse.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  @override
  Future<int> setLyricOffset(String key, int offsetMs) {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$baseUrl/api/lyrics/offset'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'key': key, 'offset_ms': offsetMs}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('offset: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['offset_ms'] as num?)?.toInt() ?? offsetMs;
    });
  }

  @override
  Future<DownloaderStatus> fetchDownloader() {
    return _withClient((client) async {
      final res = await client
          .get(Uri.parse('$baseUrl/api/downloader'))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('downloader: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      return DownloaderStatus.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  @override
  Future<DownloaderStatus> postDownloaderUpdate() {
    return _withClient((client) async {
      final res = await client
          .post(Uri.parse('$baseUrl/api/downloader/update'))
          .timeout(const Duration(seconds: 60));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('update: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      return DownloaderStatus.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  @override
  Future<DownloaderStatus> postDownloaderRecheck() {
    return _withClient((client) async {
      final res = await client
          .post(Uri.parse('$baseUrl/api/downloader/recheck'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('recheck: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      return DownloaderStatus.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  @override
  Future<DownloaderStatus> postDownloaderRuntime(String setting) {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$baseUrl/api/downloader/runtime'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'setting': setting}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('runtime setting: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      return DownloaderStatus.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  @override
  Future<bool> fetchCookiesStatus() {
    return _withClient((client) async {
      final res = await client
          .get(Uri.parse('$baseUrl/api/cookies'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('cookies: ${res.statusCode}',
            statusCode: res.statusCode);
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body['present'] == true;
    });
  }

  @override
  Future<void> postCookies(String content) {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$baseUrl/api/cookies'),
            headers: {'Content-Type': 'text/plain'},
            body: content,
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 400) {
        final msg = res.body.trim();
        throw MusicApiException(
          msg.isEmpty ? 'not a cookie export' : msg,
          statusCode: 400,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw MusicApiException('cookies: ${res.statusCode}',
            statusCode: res.statusCode);
      }
    });
  }
}
