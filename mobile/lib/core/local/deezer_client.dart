import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/music_models.dart';

/// Direct Deezer public catalog client (no API key required) mirroring
/// `crates/server` `/api/suggest`, `/api/search`, `/api/autocomplete`, and
/// track contributor enrichment.
class DeezerClient {
  DeezerClient({http.Client Function()? clientFactory})
      : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;

  static const _base = 'https://api.deezer.com';

  Future<T> _withClient<T>(Future<T> Function(http.Client c) fn) async {
    final c = _clientFactory();
    try {
      return await fn(c);
    } finally {
      c.close();
    }
  }

  /// Chart suggestions (top 15 global trending tracks).
  Future<List<SearchHit>> fetchSuggestions() => fetchChartByGenre(0);

  /// Trending tracks for a given Deezer genre ID (with search fallback).
  Future<List<SearchHit>> fetchChartByGenre(
    int genreId, {
    String fallbackQuery = 'top hits',
  }) {
    return _withClient((c) async {
      final res = await c
          .get(Uri.parse('$_base/chart/$genreId/tracks?limit=20'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final data = body['data'] as List<dynamic>? ?? const [];
        final parsed = data
            .whereType<Map<String, dynamic>>()
            .map(_parseTrack)
            .whereType<SearchHit>()
            .toList();
        if (parsed.isNotEmpty) return parsed;
      }
      if (genreId != 0) {
        final uri = Uri.parse('$_base/search')
            .replace(queryParameters: {'q': fallbackQuery, 'limit': '20'});
        final fallback = await c.get(uri).timeout(const Duration(seconds: 15));
        if (fallback.statusCode >= 200 && fallback.statusCode < 300) {
          final body = jsonDecode(fallback.body) as Map<String, dynamic>;
          final data = body['data'] as List<dynamic>? ?? const [];
          return data
              .whereType<Map<String, dynamic>>()
              .map(_parseTrack)
              .whereType<SearchHit>()
              .toList();
        }
      }
      throw Exception('Catalog unavailable (${res.statusCode})');
    });
  }

  /// Featured curated playlists for the homepage carousel.
  Future<List<CuratedPlaylist>> fetchFeaturedPlaylists({
    int genreId = 0,
    String fallbackQuery = '',
  }) {
    return _withClient((c) async {
      if (genreId != 0 && fallbackQuery.trim().isNotEmpty) {
        final uri = Uri.parse('$_base/search/playlist')
            .replace(queryParameters: {'q': fallbackQuery, 'limit': '12'});
        final res = await c.get(uri).timeout(const Duration(seconds: 15));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          final list = (body['data'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(_parsePlaylist)
              .whereType<CuratedPlaylist>()
              .toList();
          if (list.isNotEmpty) return list;
        }
      }
      final res = await c
          .get(Uri.parse('$_base/chart/0/playlists?limit=12'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return const [];
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as List<dynamic>? ?? const [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(_parsePlaylist)
          .whereType<CuratedPlaylist>()
          .toList();
    });
  }

  /// Fetch tracks inside a curated Deezer playlist.
  Future<List<SearchHit>> fetchPlaylistTracks(int playlistId) {
    return _withClient((c) async {
      final res = await c
          .get(Uri.parse('$_base/playlist/$playlistId/tracks?limit=50'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Playlist unavailable (${res.statusCode})');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as List<dynamic>? ?? const [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(_parseTrack)
          .whereType<SearchHit>()
          .toList();
    });
  }

  /// Search Deezer playlists.
  Future<List<CuratedPlaylist>> searchPlaylists(String query) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(const []);
    return _withClient((c) async {
      final uri = Uri.parse('$_base/search/playlist')
          .replace(queryParameters: {'q': q, 'limit': '15'});
      final res = await c.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Playlist search failed (${res.statusCode})');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['data'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_parsePlaylist)
          .whereType<CuratedPlaylist>()
          .toList();
    });
  }

  /// Search Deezer artists.
  Future<List<ArtistSummary>> searchArtists(String query) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(const []);
    return _withClient((c) async {
      final uri = Uri.parse('$_base/search/artist')
          .replace(queryParameters: {'q': q, 'limit': '15'});
      final res = await c.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Artist search failed (${res.statusCode})');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['data'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_parseArtist)
          .whereType<ArtistSummary>()
          .toList();
    });
  }

  /// Search Deezer albums.
  Future<List<AlbumSummary>> searchAlbums(String query) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(const []);
    return _withClient((c) async {
      final uri = Uri.parse('$_base/search/album')
          .replace(queryParameters: {'q': q, 'limit': '15'});
      final res = await c.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Album search failed (${res.statusCode})');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['data'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_parseAlbum)
          .whereType<AlbumSummary>()
          .toList();
    });
  }

  /// Artist detail: profile + top tracks + albums.
  Future<({ArtistSummary artist, List<SearchHit> topTracks, List<AlbumSummary> albums})>
      fetchArtistDetail(int artistId) {
    return _withClient((c) async {
      final results = await Future.wait([
        c.get(Uri.parse('$_base/artist/$artistId')).timeout(const Duration(seconds: 15)),
        c.get(Uri.parse('$_base/artist/$artistId/top?limit=25')).timeout(const Duration(seconds: 15)),
        c.get(Uri.parse('$_base/artist/$artistId/albums?limit=20')).timeout(const Duration(seconds: 15)),
      ]);
      final artistBody = jsonDecode(results[0].body) as Map<String, dynamic>;
      final artist = _parseArtist(artistBody) ??
          ArtistSummary(id: artistId, name: 'Artist', pictureUrl: '');
      final topBody = jsonDecode(results[1].body) as Map<String, dynamic>;
      final topTracks = (topBody['data'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_parseTrack)
          .whereType<SearchHit>()
          .toList();
      final albumsBody = jsonDecode(results[2].body) as Map<String, dynamic>;
      final albums = (albumsBody['data'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((raw) => _parseAlbum(raw, fallbackArtist: artist.name, fallbackArtistId: artist.id))
          .whereType<AlbumSummary>()
          .toList();
      return (artist: artist, topTracks: topTracks, albums: albums);
    });
  }

  /// Album detail: album info + tracklist.
  Future<({AlbumSummary album, List<SearchHit> tracks})> fetchAlbumDetail(
    int albumId,
  ) {
    return _withClient((c) async {
      final res = await c
          .get(Uri.parse('$_base/album/$albumId'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Album unavailable (${res.statusCode})');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final album = _parseAlbum(body) ??
          AlbumSummary(
            id: albumId,
            title: 'Album',
            artist: '',
            coverUrl: '',
          );
      final tracksMap = body['tracks'] as Map<String, dynamic>?;
      final rawTracks = tracksMap?['data'] as List<dynamic>? ?? const [];
      final tracks = rawTracks
          .whereType<Map<String, dynamic>>()
          .map((t) => _parseTrack({
                ...t,
                if (t['album'] == null)
                  'album': {
                    'title': album.title,
                    'cover_big': album.coverUrl,
                  },
              }))
          .whereType<SearchHit>()
          .toList();
      return (album: album, tracks: tracks);
    });
  }

  /// Smart Autoplay Radio: finds related tracks for a given track via its
  /// artist's radio/top tracks.
  Future<List<SearchHit>> fetchRelatedTracks(Song seed) {
    return _withClient((c) async {
      int? artistId;
      final dz = seed.deezerId;
      if (dz != null) {
        try {
          final tr = await c
              .get(Uri.parse('$_base/track/$dz'))
              .timeout(const Duration(seconds: 10));
          if (tr.statusCode >= 200 && tr.statusCode < 300) {
            final body = jsonDecode(tr.body) as Map<String, dynamic>;
            artistId = ((body['artist'] as Map?)?['id'] as num?)?.toInt();
          }
        } catch (_) {}
      }

      if (artistId != null && artistId > 0) {
        final radioRes = await c
            .get(Uri.parse('$_base/artist/$artistId/radio?limit=15'))
            .timeout(const Duration(seconds: 12));
        if (radioRes.statusCode >= 200 && radioRes.statusCode < 300) {
          final body = jsonDecode(radioRes.body) as Map<String, dynamic>;
          final tracks = (body['data'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(_parseTrack)
              .whereType<SearchHit>()
              .where((h) => h.dz != dz)
              .toList();
          if (tracks.isNotEmpty) return tracks;
        }
      }

      // Fallback: search by primary artist name
      final primaryArtist = seed.artist.split(',').first.trim();
      if (primaryArtist.isEmpty) return const [];
      final uri = Uri.parse('$_base/search')
          .replace(queryParameters: {'q': primaryArtist, 'limit': '12'});
      final res = await c.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return (body['data'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_parseTrack)
          .whereType<SearchHit>()
          .where((h) => h.dz != dz)
          .toList();
    });
  }

  static CuratedPlaylist? _parsePlaylist(Map<String, dynamic> p) {
    final id = (p['id'] as num?)?.toInt();
    final title = (p['title'] as String? ?? '').trim();
    if (id == null || id <= 0 || title.isEmpty) return null;
    final userObj = p['user'];
    final creator = userObj is Map<String, dynamic>
        ? ((userObj['name'] as String?) ?? 'Songnest Picks').trim()
        : 'Songnest Picks';
    final cover = (p['picture_big'] as String?) ??
        (p['picture_xl'] as String?) ??
        (p['picture_medium'] as String?) ??
        (p['picture'] as String?) ??
        '';
    return CuratedPlaylist(
      id: id,
      title: title,
      creator: creator,
      coverUrl: cover,
      trackCount: (p['nb_tracks'] as num?)?.toInt() ?? 0,
    );
  }

  static ArtistSummary? _parseArtist(Map<String, dynamic> a) {
    final id = (a['id'] as num?)?.toInt();
    final name = (a['name'] as String? ?? '').trim();
    if (id == null || id <= 0 || name.isEmpty) return null;
    final pic = (a['picture_big'] as String?) ??
        (a['picture_xl'] as String?) ??
        (a['picture_medium'] as String?) ??
        (a['picture'] as String?) ??
        '';
    return ArtistSummary(
      id: id,
      name: name,
      pictureUrl: pic,
      fans: (a['nb_fan'] as num?)?.toInt() ?? 0,
      albumCount: (a['nb_album'] as num?)?.toInt() ?? 0,
    );
  }

  static AlbumSummary? _parseAlbum(
    Map<String, dynamic> a, {
    String fallbackArtist = '',
    int? fallbackArtistId,
  }) {
    final id = (a['id'] as num?)?.toInt();
    final title = (a['title'] as String? ?? '').trim();
    if (id == null || id <= 0 || title.isEmpty) return null;
    final artistObj = a['artist'];
    final artist = artistObj is Map<String, dynamic>
        ? ((artistObj['name'] as String?) ?? fallbackArtist).trim()
        : fallbackArtist;
    final artistId = artistObj is Map<String, dynamic>
        ? (artistObj['id'] as num?)?.toInt() ?? fallbackArtistId
        : fallbackArtistId;
    final cover = (a['cover_big'] as String?) ??
        (a['cover_xl'] as String?) ??
        (a['cover_medium'] as String?) ??
        (a['cover'] as String?) ??
        '';
    return AlbumSummary(
      id: id,
      title: title,
      artist: artist,
      artistId: artistId,
      coverUrl: cover,
      trackCount: (a['nb_tracks'] as num?)?.toInt() ?? 0,
      releaseDate: (a['release_date'] as String? ?? '').trim(),
    );
  }

  /// Full catalog search (top 15 hits).
  Future<List<SearchHit>> searchSongs(String query) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(const []);
    return _withClient((c) async {
      final uri = Uri.parse('$_base/search')
          .replace(queryParameters: {'q': q, 'limit': '15'});
      final res = await c.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Search failed (${res.statusCode})');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as List<dynamic>? ?? const [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(_parseTrack)
          .whereType<SearchHit>()
          .toList();
    });
  }

  /// Fast typeahead autocomplete (capped to 6 hits).
  Future<List<SearchHit>> fetchAutocomplete(String query) {
    final q = query.trim();
    if (q.length < 2) return Future.value(const []);
    return _withClient((c) async {
      final uri = Uri.parse('$_base/search')
          .replace(queryParameters: {'q': q, 'limit': '6'});
      final res = await c.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return const [];
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as List<dynamic>? ?? const [];
      return data
          .whereType<Map<String, dynamic>>()
          .map((item) => _parseTrack(item, preferShortTitle: true))
          .whereType<SearchHit>()
          .toList();
    });
  }

  /// Fetch full track metadata including all contributor credits.
  Future<SearchHit> fetchTrack(int dz) {
    return _withClient((c) async {
      final res = await c
          .get(Uri.parse('$_base/track/$dz'))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Track lookup failed (${res.statusCode})');
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final hit = _parseTrack(body);
      if (hit == null) throw Exception('Track not found');
      return hit;
    });
  }

  static SearchHit? _parseTrack(
    Map<String, dynamic> t, {
    bool preferShortTitle = false,
  }) {
    final id = (t['id'] as num?)?.toInt();
    if (id == null || id <= 0) return null;

    final rawTitle = preferShortTitle
        ? ((t['title_short'] as String?) ?? (t['title'] as String?) ?? '')
        : ((t['title'] as String?) ?? (t['title_short'] as String?) ?? '');
    if (rawTitle.trim().isEmpty) return null;

    final contributors = t['contributors'];
    String artist = '';
    if (contributors is List && contributors.isNotEmpty) {
      final names = contributors
          .whereType<Map<String, dynamic>>()
          .map((c) => (c['name'] as String?)?.trim() ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) artist = names.join(', ');
    }
    if (artist.isEmpty) {
      final artistObj = t['artist'];
      if (artistObj is Map<String, dynamic>) {
        artist = (artistObj['name'] as String?)?.trim() ?? '';
      }
    }

    var albumTitle = '';
    var cover = '';
    final albumObj = t['album'];
    if (albumObj is Map<String, dynamic>) {
      albumTitle = (albumObj['title'] as String?)?.trim() ?? '';
      cover = (albumObj['cover_big'] as String?) ??
          (albumObj['cover_xl'] as String?) ??
          (albumObj['cover_medium'] as String?) ??
          (albumObj['cover'] as String?) ??
          '';
    }

    return SearchHit(
      dz: id,
      title: rawTitle.trim(),
      artist: artist,
      album: albumTitle,
      duration: (t['duration'] as num?)?.round() ?? 0,
      cover: cover,
    );
  }
}
