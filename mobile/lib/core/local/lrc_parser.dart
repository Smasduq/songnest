import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/music_models.dart';

const String kLrclibBase = 'https://lrclib.net';
const String kLrclibUserAgent = 'Songnest v0.6.1 (songnest.smasduq.xyz)';

const List<String> _kVersionBits = [
  'remaster',
  'radio edit',
  'single version',
  'album version',
  'acoustic',
  'live',
  'bonus',
  'deluxe',
  'extended',
  'club mix',
  'instrumental',
  'karaoke',
  'sped up',
  'slowed',
  'reverb',
  '8d',
  'tiktok',
  'slowed +',
  'official audio',
  'official video',
  'lyric video',
  'visualizer',
  'explicit',
  'clean',
];

/// Strips `(feat. ...)`, `[Radio Edit]`, `- Remastered 2011`, etc. for clean
/// LRCLIB matching (Dart port + enhancements over `crates/core/src/lyrics.rs`).
String normalizeLyricTitle(String raw) {
  var s = raw.trim();

  // Strip bracketed (feat. ...) / [ft. ...] / (with ...)
  while (true) {
    final lower = s.toLowerCase();
    (int, int)? cut;
    for (final pair in [('(', ')'), ('[', ']')]) {
      var search = 0;
      while (true) {
        final o = lower.indexOf(pair.$1, search);
        if (o < 0) break;
        final c = lower.indexOf(pair.$2, o);
        if (c < 0) break;
        final inner = lower.substring(o + 1, c);
        if (inner.contains('feat') ||
            inner.contains('ft.') ||
            inner.contains('featuring') ||
            inner.trimLeft().startsWith('with ') ||
            inner.contains(' with ')) {
          cut = (o, c + 1);
          break;
        }
        search = c + 1;
      }
      if (cut != null) break;
    }
    if (cut == null) break;
    s = '${s.substring(0, cut.$1)} ${s.substring(cut.$2)}'
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  // Strip bare trailing "feat. ..." / "ft. ..."
  s = s.replaceAll(
    RegExp(r'\s+(feat\.?|ft\.?|featuring)\s+.*$', caseSensitive: false),
    '',
  );

  // Trailing " - <version>" suffixes
  while (true) {
    final lower = s.toLowerCase();
    final idx = lower.lastIndexOf(' - ');
    if (idx < 0) break;
    final tail = lower.substring(idx + 3);
    if (_kVersionBits.any(tail.contains)) {
      s = s.substring(0, idx).trimRight();
    } else {
      break;
    }
  }

  // Trailing bracketed version tags: "(Remastered ...)", "[Radio Edit]"
  while (true) {
    final lower = s.toLowerCase().trimRight();
    String? open;
    if (lower.endsWith(')')) {
      open = '(';
    } else if (lower.endsWith(']')) {
      open = '[';
    } else {
      break;
    }
    final o = lower.lastIndexOf(open);
    if (o < 0) break;
    final inner = lower.substring(o + 1, lower.length - 1);
    if (_kVersionBits.any(inner.contains)) {
      s = s.substring(0, o).trimRight();
    } else {
      break;
    }
  }

  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Extracts the primary artist from multi-artist credits like
/// `"The Weeknd, Playboi Carti"` or `"Burna Boy & Ed Sheeran"`.
String primaryArtistOf(String artist) {
  final clean = artist.trim();
  if (clean.isEmpty) return '';
  final split = clean.split(
    RegExp(r'\s*(?:,|;|&|feat\.?|ft\.?|featuring|\bx\b)\s*', caseSensitive: false),
  );
  return split.first.trim();
}

Set<String> _lyricTokens(String s) {
  return s
      .toLowerCase()
      .replaceAll(RegExp(r"['’]"), '')
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toSet();
}

double _tokenOverlap(Set<String> want, Set<String> cand) {
  if (want.isEmpty || cand.isEmpty) return 0.0;
  final hits = want.where(cand.contains).length;
  return hits / want.length;
}

/// Scores an LRCLIB search candidate against the requested track, strongly
/// preferring accurate title + artist + synced lyrics while tolerating modest
/// YouTube/radio-edit duration differences (up to ~35s).
double scoreLrclibCandidate({
  required Map<String, dynamic> candidate,
  required String wantedTitle,
  required String wantedArtist,
  required int durationSecs,
}) {
  final isInst = candidate['instrumental'] == true;
  final synced = (candidate['syncedLyrics'] as String?)?.trim() ?? '';
  final plain = (candidate['plainLyrics'] as String?)?.trim() ?? '';
  final hasSynced = synced.isNotEmpty;
  final hasPlain = plain.isNotEmpty;
  if (!isInst && !hasSynced && !hasPlain) return -999;

  final candTitleRaw = (candidate['trackName'] ?? candidate['name'] ?? '')
      .toString()
      .trim();
  final candArtistRaw = (candidate['artistName'] ?? '').toString().trim();

  final wantTitleNorm = normalizeLyricTitle(wantedTitle);
  final candTitleNorm = normalizeLyricTitle(candTitleRaw);

  final wantTitleToks = _lyricTokens(wantTitleNorm);
  final candTitleToks = _lyricTokens(candTitleNorm);
  final titleOverlap = _tokenOverlap(wantTitleToks, candTitleToks);
  final reverseTitleOverlap = _tokenOverlap(candTitleToks, wantTitleToks);
  final titleScore = (titleOverlap * 42.0) + (reverseTitleOverlap * 12.0);

  // Require meaningful title similarity
  if (titleOverlap < 0.5 &&
      !candTitleNorm.toLowerCase().contains(wantTitleNorm.toLowerCase()) &&
      !wantTitleNorm.toLowerCase().contains(candTitleNorm.toLowerCase())) {
    return -999;
  }

  final wantAllArtistToks = _lyricTokens(wantedArtist);
  final wantPrimaryToks = _lyricTokens(primaryArtistOf(wantedArtist));
  final candArtistToks = _lyricTokens(candArtistRaw);
  final artistOverlap = [
    _tokenOverlap(wantPrimaryToks, candArtistToks),
    _tokenOverlap(wantAllArtistToks, candArtistToks),
    _tokenOverlap(candArtistToks, wantAllArtistToks),
  ].reduce((a, b) => a > b ? a : b);

  // Reject clear artist mismatch when artist is known
  if (wantPrimaryToks.isNotEmpty && artistOverlap < 0.34) {
    return -999;
  }

  var score = titleScore + (artistOverlap * 36.0);

  // Exact normalized title bonus
  if (wantTitleNorm.toLowerCase() == candTitleNorm.toLowerCase()) {
    score += 12.0;
  }

  // Duration closeness (gentle tolerance for YouTube audio / radio edits)
  final d = (candidate['duration'] as num?)?.toDouble() ?? -1.0;
  if (durationSecs > 0 && d > 0) {
    final diff = (d - durationSecs).abs();
    if (diff > 45) return -999;
    if (diff <= 3.0) {
      score += 24.0;
    } else if (diff <= 8.0) {
      score += 16.0;
    } else if (diff <= 18.0) {
      score += 6.0;
    } else {
      score -= (diff - 18.0) * 0.6;
    }
  }

  // Strongly prefer time-synced LRC over plain lyrics
  if (hasSynced) {
    score += 26.0;
  } else if (hasPlain) {
    score += 4.0;
  }

  return score;
}

/// Exact Dart port of `parse_lrc` from `crates/core/src/lyrics.rs`.
List<LyricLine> parseLrc(String lrc) {
  final out = <LyricLine>[];
  for (final rawLine in const LineSplitter().convert(lrc)) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final stamps = <int>[];
    var pos = 0;
    var lastClose = 0;
    while (pos < line.length) {
      final o = line.indexOf('[', pos);
      if (o < 0) break;
      final c = line.indexOf(']', o);
      if (c < 0) break;
      final ms = _parseStamp(line.substring(o + 1, c));
      if (ms != null) {
        stamps.add(ms);
        lastClose = c + 1;
      } else if (o == 0) {
        stamps.clear();
        lastClose = 0;
        break;
      } else {
        break;
      }
      pos = c + 1;
    }
    if (stamps.isEmpty) continue;
    final text = line.substring(lastClose).trim();
    for (final ms in stamps) {
      out.add(LyricLine(ms: ms, text: text));
    }
  }
  out.sort((a, b) => a.ms.compareTo(b.ms));
  return out;
}

int? _parseStamp(String tag) {
  final colon = tag.indexOf(':');
  if (colon <= 0) return null;
  final mmStr = tag.substring(0, colon).trim();
  final rest = tag.substring(colon + 1);
  if (mmStr.isEmpty || !RegExp(r'^\d+$').hasMatch(mmStr)) return null;
  final mm = int.tryParse(mmStr);
  if (mm == null) return null;

  String ssStr;
  String? frac;
  final dot = rest.indexOf('.');
  if (dot >= 0) {
    ssStr = rest.substring(0, dot).trim();
    frac = rest.substring(dot + 1);
  } else {
    final c2 = rest.indexOf(':');
    if (c2 >= 0) {
      ssStr = rest.substring(0, c2).trim();
      frac = rest.substring(c2 + 1);
    } else {
      ssStr = rest.trim();
    }
  }
  if (ssStr.isEmpty || !RegExp(r'^\d+$').hasMatch(ssStr)) return null;
  final ss = int.tryParse(ssStr);
  if (ss == null || (mm > 999 || ss > 5999)) return null;

  var fracMs = 0;
  if (frac != null) {
    final digits = RegExp(r'^\d+').stringMatch(frac) ?? '';
    if (digits.length == 1) {
      fracMs = int.parse(digits) * 100;
    } else if (digits.length == 2) {
      fracMs = int.parse(digits) * 10;
    } else if (digits.length >= 3) {
      fracMs = int.parse(digits.substring(0, 3));
    }
  }
  return mm * 60000 + ss * 1000 + fracMs;
}

enum LrclibFetchError { notFound, unavailable }

class LrclibRawResult {
  const LrclibRawResult({
    this.syncedRaw,
    this.plainRaw,
    required this.instrumental,
  });

  final String? syncedRaw;
  final String? plainRaw;
  final bool instrumental;
}

LrclibRawResult? _resultFromMap(Map<String, dynamic> m) {
  final isInst = m['instrumental'] == true;
  final synced = (m['syncedLyrics'] as String?)?.trim();
  final plain = (m['plainLyrics'] as String?)?.trim();
  final hasSynced = synced != null && synced.isNotEmpty;
  final hasPlain = plain != null && plain.isNotEmpty;
  if (isInst) return const LrclibRawResult(instrumental: true);
  if (!hasSynced && !hasPlain) return null;
  return LrclibRawResult(
    syncedRaw: hasSynced ? synced : null,
    plainRaw: hasPlain ? plain : null,
    instrumental: false,
  );
}

/// Smart multi-stage LRCLIB lyrics fetcher:
/// 1. Exact `/api/get` (with primary artist + normalized title)
/// 2. Structured `/api/search?track_name=...&artist_name=...`
/// 3. Broad `/api/search?q=<primaryArtist> <cleanTitle>` & title-only fallback
/// Scores all candidates by title + artist + duration proximity and strongly
/// prefers time-synced LRC over plain lyrics.
Future<LrclibRawResult> fetchLrclibRaw({
  required String artist,
  required String title,
  required String album,
  required int durationSecs,
  http.Client Function()? clientFactory,
}) async {
  final client = (clientFactory ?? http.Client.new)();
  try {
    final track = normalizeLyricTitle(title);
    final primaryArtist = primaryArtistOf(artist);
    final headers = {'User-Agent': kLrclibUserAgent};
    var sawNetworkSuccess = false;

    // 1. Exact lookup (skip only if both artist & track are empty)
    if (primaryArtist.isNotEmpty && track.isNotEmpty) {
      final getUri = Uri.parse('$kLrclibBase/api/get').replace(
        queryParameters: {
          'artist_name': primaryArtist,
          'track_name': track,
          if (album.trim().isNotEmpty) 'album_name': album.trim(),
          if (durationSecs > 0) 'duration': '$durationSecs',
        },
      );
      try {
        final res = await client
            .get(getUri, headers: headers)
            .timeout(const Duration(seconds: 10));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          sawNetworkSuccess = true;
          final got = jsonDecode(res.body) as Map<String, dynamic>;
          final parsed = _resultFromMap(got);
          // If exact hit has synced lyrics or is instrumental, return immediately!
          // If it only has plain lyrics, still check search below for a synced version.
          if (parsed != null &&
              (parsed.instrumental || parsed.syncedRaw != null)) {
            return parsed;
          }
        } else if (res.statusCode == 404) {
          sawNetworkSuccess = true;
        }
      } catch (_) {
        // Continue to search stages.
      }
    }

    // 2. Collect candidates from structured search + broad query search
    final searchUris = <Uri>[
      if (track.isNotEmpty && primaryArtist.isNotEmpty)
        Uri.parse('$kLrclibBase/api/search').replace(
          queryParameters: {
            'track_name': track,
            'artist_name': primaryArtist,
          },
        ),
      if (track.isNotEmpty)
        Uri.parse('$kLrclibBase/api/search').replace(
          queryParameters: {
            'q': primaryArtist.isNotEmpty ? '$primaryArtist $track' : track,
          },
        ),
    ];

    final candidates = <Map<String, dynamic>>[];
    final seenIds = <Object>{};

    Future<void> runSearchUri(Uri uri) async {
      final res = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        sawNetworkSuccess = true;
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          for (final item in decoded.whereType<Map<String, dynamic>>()) {
            final key = item['id'] ??
                '${item['artistName']}|${item['trackName']}|${item['duration']}';
            if (seenIds.add(key)) candidates.add(item);
          }
        }
      }
    }

    for (final uri in searchUris) {
      try {
        await runSearchUri(uri);
        // If structured search already gave a great synced candidate, stop early!
        final hasGreatSynced = candidates.any((c) {
          final hasSynced =
              ((c['syncedLyrics'] as String?)?.trim().isNotEmpty ?? false);
          return hasSynced &&
              scoreLrclibCandidate(
                    candidate: c,
                    wantedTitle: track,
                    wantedArtist: artist,
                    durationSecs: durationSecs,
                  ) >=
                  85.0;
        });
        if (hasGreatSynced) break;
      } catch (_) {
        // Try next query.
      }
    }

    // 3. Final fallback: title-only search filtered strictly by artist tokens
    if (candidates.isEmpty && track.isNotEmpty && primaryArtist.isNotEmpty) {
      try {
        await runSearchUri(
          Uri.parse('$kLrclibBase/api/search').replace(
            queryParameters: {'q': track},
          ),
        );
      } catch (_) {}
    }

    if (!sawNetworkSuccess) {
      throw LrclibFetchError.unavailable;
    }

    Map<String, dynamic>? bestMap;
    var bestScore = 45.0; // Minimum confidence threshold
    for (final cand in candidates) {
      final s = scoreLrclibCandidate(
        candidate: cand,
        wantedTitle: track,
        wantedArtist: artist,
        durationSecs: durationSecs,
      );
      if (s > bestScore) {
        bestScore = s;
        bestMap = cand;
      }
    }

    if (bestMap != null) {
      final parsed = _resultFromMap(bestMap);
      if (parsed != null) return parsed;
    }

    throw LrclibFetchError.notFound;
  } on LrclibFetchError {
    rethrow;
  } catch (_) {
    throw LrclibFetchError.unavailable;
  } finally {
    client.close();
  }
}
