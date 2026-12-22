import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/music_models.dart';

const String kLrclibBase = 'https://lrclib.net';
const String kLrclibUserAgent = 'Songnest v0.4.3 (songnest.smasduq.xyz)';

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
];

/// Exact Dart port of `normalize_title` from `crates/core/src/lyrics.rs`.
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

/// Fetches raw LRC/plain lyrics from LRCLIB (exact `/api/get` then `/api/search`
/// duration-closest fallback within ~2s), mirroring `crates/core/src/lyrics.rs`.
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
    final headers = {'User-Agent': kLrclibUserAgent};

    // 1. Exact lookup
    final getUri = Uri.parse('$kLrclibBase/api/get').replace(
      queryParameters: {
        'artist_name': artist,
        'track_name': track,
        'album_name': album,
        if (durationSecs > 0) 'duration': '$durationSecs',
      },
    );
    final res = await client
        .get(getUri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (res.statusCode >= 200 && res.statusCode < 300) {
      final got = jsonDecode(res.body) as Map<String, dynamic>;
      if (got['instrumental'] == true) {
        return const LrclibRawResult(instrumental: true);
      }
      final synced = (got['syncedLyrics'] as String?)?.trim();
      final plain = (got['plainLyrics'] as String?)?.trim();
      if ((synced == null || synced.isEmpty) &&
          (plain == null || plain.isEmpty)) {
        throw LrclibFetchError.notFound;
      }
      return LrclibRawResult(
        syncedRaw: synced != null && synced.isNotEmpty ? synced : null,
        plainRaw: plain != null && plain.isNotEmpty ? plain : null,
        instrumental: false,
      );
    }

    if (res.statusCode != 404) {
      throw LrclibFetchError.unavailable;
    }

    // 2. Fallback search, picking duration-closest hit (tolerance <= 2.5s if duration known)
    final searchUri = Uri.parse('$kLrclibBase/api/search').replace(
      queryParameters: {'q': '$artist $track'},
    );
    final searchRes = await client
        .get(searchUri, headers: headers)
        .timeout(const Duration(seconds: 10));
    if (searchRes.statusCode < 200 || searchRes.statusCode >= 300) {
      throw LrclibFetchError.unavailable;
    }
    final hits = (jsonDecode(searchRes.body) as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .toList();

    LrclibRawResult? best;
    double bestDiff = double.infinity;

    for (final h in hits) {
      final d = (h['duration'] as num?)?.toDouble() ?? -1.0;
      final diff = durationSecs > 0 && d >= 0
          ? (d - durationSecs).abs()
          : 0.0;
      if (durationSecs > 0 && (d < 0 || diff > 2.5)) continue;

      final isInst = h['instrumental'] == true;
      final synced = (h['syncedLyrics'] as String?)?.trim();
      final plain = (h['plainLyrics'] as String?)?.trim();
      final hasSynced = synced != null && synced.isNotEmpty;
      final hasPlain = plain != null && plain.isNotEmpty;
      if (!isInst && !hasSynced && !hasPlain) continue;

      // Prefer synced over plain at similar duration
      final penalty = hasSynced ? 0.0 : 0.4;
      if (diff + penalty < bestDiff) {
        bestDiff = diff + penalty;
        best = LrclibRawResult(
          syncedRaw: hasSynced ? synced : null,
          plainRaw: hasPlain ? plain : null,
          instrumental: isInst,
        );
      }
    }

    if (best != null) return best;
    throw LrclibFetchError.notFound;
  } on LrclibFetchError {
    rethrow;
  } catch (_) {
    throw LrclibFetchError.unavailable;
  } finally {
    client.close();
  }
}
