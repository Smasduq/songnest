import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../api/music_api_client.dart';

/// Resolved direct audio stream metadata.
class ResolvedAudioStream {
  const ResolvedAudioStream({
    required this.url,
    required this.ext,
    required this.contentLength,
    required this.userAgent,
    this.clientName = '',
  });

  final String url;
  final String ext;
  final int contentLength;
  final String userAgent;
  final String clientName;
}

class _InnerTubeClientSpec {
  const _InnerTubeClientSpec({
    required this.name,
    required this.userAgent,
    required this.clientPayload,
  });

  final String name;
  final String userAgent;
  final Map<String, dynamic> clientPayload;
}

const List<_InnerTubeClientSpec> _kClients = [
  _InnerTubeClientSpec(
    name: 'ANDROID_VR',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    clientPayload: {
      'clientName': 'ANDROID_VR',
      'clientVersion': '1.60.19',
      'deviceMake': 'Oculus',
      'deviceModel': 'Quest 3',
      'androidSdkVersion': 32,
      'osName': 'Android',
      'osVersion': '12L',
      'hl': 'en',
      'gl': 'US',
    },
  ),
  _InnerTubeClientSpec(
    name: 'ANDROID',
    userAgent:
        'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
    clientPayload: {
      'clientName': 'ANDROID',
      'clientVersion': '20.10.38',
      'androidSdkVersion': 30,
      'hl': 'en',
      'gl': 'US',
    },
  ),
  _InnerTubeClientSpec(
    name: 'IOS',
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
      'gl': 'US',
    },
  ),
];

/// Resolves direct playable audio-only streams for a YouTube `videoId` via
/// InnerTube `/youtubei/v1/player` (ANDROID_VR -> ANDROID -> IOS) with a
/// fallback to `youtube_explode_dart`.
class InnerTubeStreamResolver {
  InnerTubeStreamResolver({http.Client Function()? clientFactory})
      : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;

  Future<ResolvedAudioStream> resolveAudio(
    String videoId, {
    YoutubeExplode? ytFallback,
    Set<String> excludeClients = const {},
  }) async {
    Object? lastError;

    // 1. Direct InnerTube ANDROID_VR -> ANDROID -> IOS (fast, sub-second)
    for (final spec in _kClients) {
      if (excludeClients.contains(spec.name)) continue;
      try {
        final stream = await _resolveViaInnerTube(videoId, spec);
        if (stream != null) return stream;
      } catch (e) {
        lastError = e;
      }
    }

    // 2. Fallback to youtube_explode_dart across multiple clients
    if (excludeClients.contains('YT_EXPLODE')) {
      throw MusicApiException(
        'Could not load audio stream (${lastError ?? 'all clients exhausted'})',
      );
    }
    final yt = ytFallback ?? YoutubeExplode();
    try {
      final manifest = await yt.videos.streamsClient
          .getManifest(
            videoId,
            ytClients: [
              YoutubeApiClient.androidVr,
              YoutubeApiClient.ios,
              YoutubeApiClient.androidSdkless,
              YoutubeApiClient.tv,
            ],
            requireWatchPage: false,
          )
          .timeout(const Duration(seconds: 20));
      final audioStreams = manifest.audioOnly.toList();
      if (audioStreams.isEmpty) {
        throw const MusicApiException('No playable audio stream found');
      }
      final m4a = audioStreams
          .where((s) => s.container.name.toLowerCase() == 'mp4')
          .toList()
        ..sort((a, b) =>
            b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
      final best = m4a.isNotEmpty
          ? m4a.first
          : (audioStreams
                ..sort((a, b) => b.bitrate.bitsPerSecond
                    .compareTo(a.bitrate.bitsPerSecond)))
              .first;
      final ext = best.container.name.toLowerCase() == 'mp4'
          ? 'm4a'
          : best.container.name.toLowerCase();
      return ResolvedAudioStream(
        url: best.url.toString(),
        ext: ext,
        contentLength: best.size.totalBytes,
        userAgent: _kClients.first.userAgent,
        clientName: 'YT_EXPLODE',
      );
    } catch (e) {
      throw MusicApiException(
        'Could not load audio stream (${lastError ?? e})',
      );
    } finally {
      if (ytFallback == null) yt.close();
    }
  }

  Future<ResolvedAudioStream?> _resolveViaInnerTube(
    String videoId,
    _InnerTubeClientSpec spec,
  ) async {
    final client = _clientFactory();
    try {
      final res = await client
          .post(
            Uri.parse(
              'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
            ),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': spec.userAgent,
            },
            body: jsonEncode({
              'videoId': videoId,
              'context': {'client': spec.clientPayload},
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode < 200 || res.statusCode >= 300) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final playability = body['playabilityStatus'] as Map<String, dynamic>?;
      if (playability?['status'] != 'OK') return null;

      final streaming = body['streamingData'] as Map<String, dynamic>?;
      final adaptive = (streaming?['adaptiveFormats'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .where((f) {
        final mime = (f['mimeType'] as String? ?? '').toLowerCase();
        final url = (f['url'] as String? ?? '').trim();
        return mime.startsWith('audio/') && url.isNotEmpty;
      }).toList();

      if (adaptive.isEmpty) return null;

      // Prefer audio/mp4 (AAC/m4a, universal ExoPlayer support) by highest bitrate.
      final mp4 = adaptive
          .where((f) => (f['mimeType'] as String).toLowerCase().contains('mp4'))
          .toList()
        ..sort((a, b) =>
            ((b['bitrate'] as num?) ?? 0).compareTo((a['bitrate'] as num?) ?? 0));

      final chosen = mp4.isNotEmpty
          ? mp4.first
          : (adaptive
                ..sort((a, b) => ((b['bitrate'] as num?) ?? 0)
                    .compareTo((a['bitrate'] as num?) ?? 0)))
              .first;

      final mime = (chosen['mimeType'] as String? ?? '').toLowerCase();
      final ext = mime.contains('mp4')
          ? 'm4a'
          : mime.contains('webm')
              ? 'webm'
              : 'm4a';
      final contentLen =
          int.tryParse('${chosen['contentLength'] ?? '0'}') ?? 0;

      return ResolvedAudioStream(
        url: chosen['url'] as String,
        ext: ext,
        contentLength: contentLen,
        userAgent: spec.userAgent,
        clientName: spec.name,
      );
    } finally {
      client.close();
    }
  }
}
