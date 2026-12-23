import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../api/music_api_client.dart';

/// Resolved playable audio stream metadata (either a direct file URL or an HLS
/// audio-only `.m3u8` playlist).
class ResolvedAudioStream {
  const ResolvedAudioStream({
    required this.url,
    required this.ext,
    required this.contentLength,
    required this.userAgent,
    this.clientName = '',
    this.isHls = false,
  });

  final String url;
  final String ext;
  final int contentLength;
  final String userAgent;
  final String clientName;
  final bool isHls;
}

/// Lightweight YouTube search result returned by InnerTube `/youtubei/v1/search`.
class YouTubeSearchHit {
  const YouTubeSearchHit({
    required this.videoId,
    required this.title,
    required this.author,
    this.durationSecs,
  });

  final String videoId;
  final String title;
  final String author;
  final int? durationSecs;
}

class _InnerTubeClientSpec {
  const _InnerTubeClientSpec({
    required this.name,
    required this.clientId,
    required this.clientVersion,
    required this.userAgent,
    required this.clientPayload,
  });

  final String name;
  final String clientId;
  final String clientVersion;
  final String userAgent;
  final Map<String, dynamic> clientPayload;
}

const String _kWebClientVersion = '2.20260708.00.00';
const String _kWebUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';

/// Late-2026 JS-less InnerTube clients ordered by reliability.
///
/// Matches yt-dlp's `_DEFAULT_JSLESS_CLIENTS` (`VISIONOS`, `IOS_PRODUCER`)
/// followed by `IOS` and `ANDROID`. `ANDROID_VR` is intentionally excluded
/// because YouTube globally 403s all `ANDROID_VR` formats without a GVS PO
/// token since August 2026.
const List<_InnerTubeClientSpec> _kClients = [
  _InnerTubeClientSpec(
    name: 'VISIONOS',
    clientId: '101',
    clientVersion: '1.02',
    userAgent:
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    clientPayload: {
      'clientName': 'VISIONOS',
      'clientVersion': '1.02',
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
      'hl': 'en',
    },
  ),
  _InnerTubeClientSpec(
    name: 'IOS_PRODUCER',
    clientId: '92',
    clientVersion: '0.147.945',
    userAgent:
        'com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
    clientPayload: {
      'clientName': 'IOS_PRODUCER',
      'clientVersion': '0.147.945',
      'deviceMake': 'Apple',
      'deviceModel': 'iPhone16,2',
      'osName': 'iPhone',
      'osVersion': '18.3.2.22D82',
      'hl': 'en',
    },
  ),
  _InnerTubeClientSpec(
    name: 'IOS',
    clientId: '5',
    clientVersion: '20.10.4',
    userAgent:
        'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
    clientPayload: {
      'clientName': 'IOS',
      'clientVersion': '20.10.4',
      'deviceMake': 'Apple',
      'deviceModel': 'iPhone16,2',
      'osName': 'iPhone',
      'osVersion': '18.3.2.22D82',
      'hl': 'en',
    },
  ),
  _InnerTubeClientSpec(
    name: 'ANDROID',
    clientId: '3',
    clientVersion: '20.10.38',
    userAgent:
        'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
    clientPayload: {
      'clientName': 'ANDROID',
      'clientVersion': '20.10.38',
      'androidSdkVersion': 30,
      'osName': 'Android',
      'osVersion': '11',
      'hl': 'en',
    },
  ),
];

/// Resolves playable audio streams and searches YouTube directly via InnerTube
/// (`VISIONOS` -> `IOS_PRODUCER` -> `IOS` -> `ANDROID`, with adaptive audio,
/// progressive fallback, and HLS audio-only `.m3u8` support), probing each
/// candidate URL before returning it so dead HTTP 403 streams never reach the
/// player.
class InnerTubeStreamResolver {
  InnerTubeStreamResolver({
    http.Client Function()? clientFactory,
    this.verifyStream = true,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;

  /// When true (default), probes each candidate stream with `Range: bytes=0-1`
  /// (or HLS segment 0) before returning it.
  final bool verifyStream;

  static const String _kCpnAlphabet =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';
  static final Random _rng = Random();

  String? _visitorData;
  DateTime? _visitorDataExpiresAt;

  static String _randomCpn() => List<String>.generate(
        16,
        (_) => _kCpnAlphabet[_rng.nextInt(_kCpnAlphabet.length)],
      ).join();

  Future<String?> _ensureVisitorData(http.Client client) async {
    final now = DateTime.now();
    if (_visitorData != null &&
        _visitorDataExpiresAt != null &&
        now.isBefore(_visitorDataExpiresAt!)) {
      return _visitorData;
    }
    try {
      final res = await client
          .post(
            Uri.parse(
              'https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false',
            ),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': _kWebUserAgent,
              'X-YouTube-Client-Name': '1',
              'X-YouTube-Client-Version': _kWebClientVersion,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB',
                  'clientVersion': _kWebClientVersion,
                  'hl': 'en',
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final ctx = body['responseContext'] as Map<String, dynamic>?;
        final vd = (ctx?['visitorData'] as String? ?? '').trim();
        if (vd.isNotEmpty) {
          _visitorData = vd;
          _visitorDataExpiresAt = now.add(const Duration(minutes: 30));
          return vd;
        }
      }
    } catch (_) {
      // Non-fatal: player/search requests still work without visitorData.
    }
    return _visitorData;
  }

  /// Fast direct YouTube search via InnerTube `/youtubei/v1/search` without
  /// scraping HTML watch/search pages.
  Future<List<YouTubeSearchHit>> searchVideos(
    String query, {
    int limit = 12,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final client = _clientFactory();
    try {
      final visitorData = await _ensureVisitorData(client);
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'User-Agent': _kWebUserAgent,
        'X-YouTube-Client-Name': '1',
        'X-YouTube-Client-Version': _kWebClientVersion,
        if (visitorData != null) 'X-Goog-Visitor-Id': visitorData,
      };
      final clientCtx = <String, dynamic>{
        'clientName': 'WEB',
        'clientVersion': _kWebClientVersion,
        'hl': 'en',
        if (visitorData != null) 'visitorData': visitorData,
      };
      final res = await client
          .post(
            Uri.parse(
              'https://www.youtube.com/youtubei/v1/search?prettyPrint=false',
            ),
            headers: headers,
            body: jsonEncode({
              'query': q,
              'context': {'client': clientCtx},
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final decoded = jsonDecode(res.body);
      final hits = <YouTubeSearchHit>[];
      final seen = <String>{};
      _collectVideoRenderers(decoded, hits, seen, limit);
      return hits;
    } catch (_) {
      return const [];
    } finally {
      client.close();
    }
  }

  static void _collectVideoRenderers(
    dynamic node,
    List<YouTubeSearchHit> out,
    Set<String> seen,
    int limit,
  ) {
    if (out.length >= limit || node == null) return;
    if (node is List) {
      for (final item in node) {
        _collectVideoRenderers(item, out, seen, limit);
        if (out.length >= limit) return;
      }
      return;
    }
    if (node is! Map) return;

    final vr = node['videoRenderer'];
    if (vr is Map) {
      final videoId = (vr['videoId'] as String? ?? '').trim();
      if (videoId.length == 11 && seen.add(videoId)) {
        final title = _extractYtText(vr['title']);
        final author = _extractYtText(vr['ownerText']).isNotEmpty
            ? _extractYtText(vr['ownerText'])
            : _extractYtText(vr['longBylineText']);
        final durText = _extractYtText(vr['lengthText']);
        final durSecs = parseDurationText(durText);
        // Skip livestreams (no duration text).
        if (title.isNotEmpty && durSecs != null && durSecs > 0) {
          out.add(
            YouTubeSearchHit(
              videoId: videoId,
              title: title,
              author: author,
              durationSecs: durSecs,
            ),
          );
          if (out.length >= limit) return;
        }
      }
    }

    for (final value in node.values) {
      if (value is Map || value is List) {
        _collectVideoRenderers(value, out, seen, limit);
        if (out.length >= limit) return;
      }
    }
  }

  static String _extractYtText(dynamic field) {
    if (field is! Map) return '';
    final simple = field['simpleText'];
    if (simple is String && simple.trim().isNotEmpty) return simple.trim();
    final runs = field['runs'];
    if (runs is List) {
      return runs
          .whereType<Map>()
          .map((r) => r['text']?.toString() ?? '')
          .join()
          .trim();
    }
    return '';
  }

  /// Parses `"3:33"` or `"1:02:15"` into seconds.
  static int? parseDurationText(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return null;
    final parts = clean.split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    var total = 0;
    for (final part in parts) {
      final n = int.tryParse(part.trim());
      if (n == null || n < 0) return null;
      total = total * 60 + n;
    }
    return total;
  }

  Future<ResolvedAudioStream> resolveAudio(
    String videoId, {
    YoutubeExplode? ytFallback,
    Set<String> excludeClients = const {},
  }) async {
    Object? lastError;

    // 1. Direct InnerTube: VISIONOS -> IOS_PRODUCER -> IOS -> ANDROID
    for (final spec in _kClients) {
      if (excludeClients.contains(spec.name)) continue;
      try {
        final stream = await _resolveViaInnerTube(videoId, spec);
        if (stream != null) return stream;
      } catch (e) {
        lastError = e;
      }
    }

    // 2. Fallback to youtube_explode_dart across non-403 clients
    if (excludeClients.contains('YT_EXPLODE')) {
      throw MusicApiException(
        'Could not load audio stream (${lastError ?? 'all clients exhausted'})',
      );
    }
    final yt = ytFallback ?? YoutubeExplode();
    final probeClient = _clientFactory();
    try {
      final manifest = await yt.videos.streamsClient
          .getManifest(
            videoId,
            ytClients: [
              YoutubeApiClient.ios,
              YoutubeApiClient.androidSdkless,
              YoutubeApiClient.tv,
            ],
            requireWatchPage: false,
          )
          .timeout(const Duration(seconds: 20));
      final audioStreams = manifest.audioOnly.toList()
        ..sort((a, b) {
          final aMp4 = a.container.name.toLowerCase() == 'mp4' ? 1 : 0;
          final bMp4 = b.container.name.toLowerCase() == 'mp4' ? 1 : 0;
          if (aMp4 != bMp4) return bMp4.compareTo(aMp4);
          return b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond);
        });
      if (audioStreams.isEmpty) {
        throw const MusicApiException('No playable audio stream found');
      }

      for (final best in audioStreams.take(3)) {
        final ext = best.container.name.toLowerCase() == 'mp4'
            ? 'm4a'
            : best.container.name.toLowerCase();
        final candidate = ResolvedAudioStream(
          url: best.url.toString(),
          ext: ext,
          contentLength: best.size.totalBytes,
          userAgent: _kClients.first.userAgent,
          clientName: 'YT_EXPLODE',
        );
        if (!verifyStream || await _probeCandidate(probeClient, candidate)) {
          return candidate;
        }
      }
      throw const MusicApiException(
        'All fallback audio streams rejected by server (HTTP 403)',
      );
    } catch (e) {
      throw MusicApiException(
        'Could not load audio stream (${lastError ?? e})',
      );
    } finally {
      probeClient.close();
      if (ytFallback == null) yt.close();
    }
  }

  Future<ResolvedAudioStream?> _resolveViaInnerTube(
    String videoId,
    _InnerTubeClientSpec spec,
  ) async {
    final client = _clientFactory();
    try {
      final visitorData = await _ensureVisitorData(client);
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'User-Agent': spec.userAgent,
        'X-YouTube-Client-Name': spec.clientId,
        'X-YouTube-Client-Version': spec.clientVersion,
        if (visitorData != null) 'X-Goog-Visitor-Id': visitorData,
      };
      final clientPayload = <String, dynamic>{
        ...spec.clientPayload,
        if (visitorData != null) 'visitorData': visitorData,
      };

      final res = await client
          .post(
            Uri.parse(
              'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
            ),
            headers: headers,
            body: jsonEncode({
              'videoId': videoId,
              'cpn': _randomCpn(),
              'contentCheckOk': true,
              'racyCheckOk': true,
              'context': {'client': clientPayload},
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode < 200 || res.statusCode >= 300) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final playability = body['playabilityStatus'] as Map<String, dynamic>?;
      if (playability?['status'] != 'OK') return null;

      final streaming = body['streamingData'] as Map<String, dynamic>?;
      if (streaming == null) return null;

      final candidates = _buildCandidates(streaming, spec);

      // Try direct adaptive/progressive candidates first.
      for (final cand in candidates) {
        if (!verifyStream || await _probeCandidate(client, cand)) {
          return cand;
        }
      }

      // Fall back to HLS audio-only `.m3u8` playlist when provided (e.g. VISIONOS/IOS).
      final hlsMasterUrl = (streaming['hlsManifestUrl'] as String? ?? '').trim();
      if (hlsMasterUrl.isNotEmpty) {
        final hlsCand =
            await _resolveHlsAudioCandidate(client, hlsMasterUrl, spec);
        if (hlsCand != null) return hlsCand;
      }

      return null;
    } finally {
      client.close();
    }
  }

  List<ResolvedAudioStream> _buildCandidates(
    Map<String, dynamic> streaming,
    _InnerTubeClientSpec spec,
  ) {
    final adaptive = (streaming['adaptiveFormats'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .where((f) {
      final mime = (f['mimeType'] as String? ?? '').toLowerCase();
      final url = (f['url'] as String? ?? '').trim();
      return mime.startsWith('audio/') && url.isNotEmpty;
    }).toList();

    final mp4Audio = adaptive
        .where((f) => (f['mimeType'] as String).toLowerCase().contains('mp4'))
        .toList()
      ..sort((a, b) =>
          ((b['bitrate'] as num?) ?? 0).compareTo((a['bitrate'] as num?) ?? 0));

    final webmAudio = adaptive
        .where((f) => (f['mimeType'] as String).toLowerCase().contains('webm'))
        .toList()
      ..sort((a, b) =>
          ((b['bitrate'] as num?) ?? 0).compareTo((a['bitrate'] as num?) ?? 0));

    final otherAudio = adaptive.where((f) {
      final m = (f['mimeType'] as String).toLowerCase();
      return !m.contains('mp4') && !m.contains('webm');
    }).toList()
      ..sort((a, b) =>
          ((b['bitrate'] as num?) ?? 0).compareTo((a['bitrate'] as num?) ?? 0));

    final progressive = (streaming['formats'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .where((f) => (f['url'] as String? ?? '').trim().isNotEmpty)
        .toList()
      ..sort((a, b) =>
          ((b['bitrate'] as num?) ?? 0).compareTo((a['bitrate'] as num?) ?? 0));

    final out = <ResolvedAudioStream>[];
    void addFirst(List<Map<String, dynamic>> list, {String? forcedExt}) {
      if (list.isEmpty) return;
      final chosen = list.first;
      final mime = (chosen['mimeType'] as String? ?? '').toLowerCase();
      final ext = forcedExt ??
          (mime.contains('mp4')
              ? 'm4a'
              : mime.contains('webm')
                  ? 'webm'
                  : 'm4a');
      final contentLen =
          int.tryParse('${chosen['contentLength'] ?? '0'}') ?? 0;
      out.add(
        ResolvedAudioStream(
          url: (chosen['url'] as String).trim(),
          ext: ext,
          contentLength: contentLen,
          userAgent: spec.userAgent,
          clientName: spec.name,
        ),
      );
    }

    addFirst(mp4Audio, forcedExt: 'm4a');
    addFirst(webmAudio, forcedExt: 'webm');
    addFirst(otherAudio);
    addFirst(progressive, forcedExt: 'mp4');
    return out;
  }

  Future<ResolvedAudioStream?> _resolveHlsAudioCandidate(
    http.Client client,
    String masterUrl,
    _InnerTubeClientSpec spec,
  ) async {
    try {
      final masterRes = await client
          .get(
            Uri.parse(masterUrl),
            headers: {'User-Agent': spec.userAgent},
          )
          .timeout(const Duration(seconds: 10));
      if (masterRes.statusCode < 200 || masterRes.statusCode >= 300) {
        return null;
      }

      final audioPlaylistUrl =
          extractAudioPlaylistFromHlsMaster(masterRes.body, masterUrl);
      if (audioPlaylistUrl == null) return null;

      final cand = ResolvedAudioStream(
        url: audioPlaylistUrl,
        ext: 'aac',
        contentLength: 0,
        userAgent: spec.userAgent,
        clientName: '${spec.name}_HLS',
        isHls: true,
      );

      if (!verifyStream) return cand;

      // Verify audio playlist + first media segment are reachable (200/206).
      final mediaRes = await client
          .get(
            Uri.parse(audioPlaylistUrl),
            headers: {'User-Agent': spec.userAgent},
          )
          .timeout(const Duration(seconds: 10));
      if (mediaRes.statusCode < 200 || mediaRes.statusCode >= 300) return null;

      final segs = extractHlsSegmentUrls(mediaRes.body, audioPlaylistUrl);
      if (segs.isEmpty) return null;

      final segOk = await _probeDirectUrl(client, segs.first, spec.userAgent);
      return segOk ? cand : null;
    } catch (_) {
      return null;
    }
  }

  /// Parses an HLS master manifest (`#EXT-X-MEDIA:TYPE=AUDIO,...`) and picks
  /// the best audio-only media playlist URI.
  static String? extractAudioPlaylistFromHlsMaster(
    String manifestBody,
    String baseUrl,
  ) {
    final baseUri = Uri.tryParse(baseUrl);
    String? bestUrl;
    var bestScore = -1;

    for (final rawLine in manifestBody.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('#EXT-X-MEDIA:')) continue;
      if (!line.contains('TYPE=AUDIO')) continue;
      final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
      if (uriMatch == null) continue;
      final rawUri = uriMatch.group(1)!.trim();
      if (rawUri.isEmpty) continue;
      final resolved = baseUri != null
          ? baseUri.resolve(rawUri).toString()
          : rawUri;

      var score = 10;
      if (line.contains('DEFAULT=YES')) score += 20;
      if (line.contains('GROUP-ID="234"') || line.contains('GROUP-ID="140"')) {
        score += 30;
      } else if (line.contains('GROUP-ID="233"') ||
          line.contains('GROUP-ID="139"')) {
        score += 15;
      }
      if (score > bestScore) {
        bestScore = score;
        bestUrl = resolved;
      }
    }
    return bestUrl;
  }

  /// Extracts ordered media segment URLs (including any `#EXT-X-MAP` init
  /// segment first) from an HLS media playlist.
  static List<String> extractHlsSegmentUrls(
    String playlistBody,
    String baseUrl,
  ) {
    final baseUri = Uri.tryParse(baseUrl);
    final urls = <String>[];
    for (final rawLine in playlistBody.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-MAP:')) {
        final m = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (m != null) {
          final rawUri = m.group(1)!.trim();
          if (rawUri.isNotEmpty) {
            urls.add(
              baseUri != null ? baseUri.resolve(rawUri).toString() : rawUri,
            );
          }
        }
        continue;
      }
      if (line.startsWith('#')) continue;
      urls.add(baseUri != null ? baseUri.resolve(line).toString() : line);
    }
    return urls;
  }

  Future<bool> _probeCandidate(
    http.Client client,
    ResolvedAudioStream candidate,
  ) {
    return _probeDirectUrl(client, candidate.url, candidate.userAgent);
  }

  Future<bool> _probeDirectUrl(
    http.Client client,
    String url,
    String userAgent,
  ) async {
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers['User-Agent'] = userAgent
        ..headers['Accept-Encoding'] = 'identity'
        ..headers['Range'] = 'bytes=0-1';
      final res = await client.send(req).timeout(const Duration(seconds: 8));
      final ok = res.statusCode == 200 || res.statusCode == 206;
      // Cancel stream immediately without reading full payload on 200 responses.
      final sub = res.stream.listen((_) {}, onError: (_) {});
      await sub.cancel();
      return ok;
    } catch (_) {
      return false;
    }
  }
}
