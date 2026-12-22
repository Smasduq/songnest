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
  Future<List<SearchHit>> fetchSuggestions() {
    return _withClient((c) async {
      final res = await c
          .get(Uri.parse('$_base/chart/0/tracks?limit=15'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Catalog unavailable (${res.statusCode})');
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
