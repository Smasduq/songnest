import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songnest_mobile/core/api/music_backend.dart';
import 'package:songnest_mobile/core/local/deezer_client.dart';
import 'package:songnest_mobile/core/local/innertube_resolver.dart';
import 'package:songnest_mobile/core/local/local_music_backend.dart';
import 'package:songnest_mobile/core/local/lrc_parser.dart';

void main() {
  group('friendlyNetworkError', () {
    test('never leaks ephemeral socket port or errno', () {
      final raw = Exception(
        'ClientException with SocketException: Connection refused '
        '(OS Error: Connection refused, errno = 111), '
        'address = 127.0.0.1, port = 47832, uri=http://127.0.0.1:8787/api/health',
      );
      final standaloneMsg = friendlyNetworkError(raw);
      expect(standaloneMsg, isNot(contains('47832')));
      expect(standaloneMsg, isNot(contains('errno')));
      expect(standaloneMsg, isNot(contains('SocketException')));
      expect(standaloneMsg, contains('internet connection'));

      final customMsg = friendlyNetworkError(
        raw,
        customServerUrl: 'http://192.168.1.50:8787',
      );
      expect(customMsg, contains('http://192.168.1.50:8787'));
      expect(customMsg, isNot(contains('47832')));
      expect(customMsg, contains('On-Device'));
    });

    test('handles timeout cleanly', () {
      final msg = friendlyNetworkError(
        Exception('TimeoutException after 0:00:10.000000: Future not completed'),
      );
      expect(msg.toLowerCase(), contains('timed out'));
    });
  });

  group('LRC parser & title normalization', () {
    test('strips feat, remastered, and version tags', () {
      expect(
        normalizeLyricTitle('Blinding Lights (feat. Rosalía) [Radio Edit]'),
        'Blinding Lights',
      );
      expect(
        normalizeLyricTitle('Bohemian Rhapsody - Remastered 2011'),
        'Bohemian Rhapsody',
      );
      expect(
        normalizeLyricTitle('Take On Me - 2015 Remaster'),
        'Take On Me',
      );
    });

    test('parses multi-timestamp lines, 2-digit and 3-digit fractions, and ignores metadata', () {
      const lrc = '''
[ar:The Weeknd]
[ti:Blinding Lights]
[00:12.50]I've been tryna call
[00:15.125][01:02.05]Chorus line
[00:20.00]
''';
      final lines = parseLrc(lrc);
      expect(lines.length, 4);
      expect(lines[0].ms, 12500);
      expect(lines[0].text, "I've been tryna call");
      expect(lines[1].ms, 15125);
      expect(lines[1].text, 'Chorus line');
      expect(lines[2].ms, 20000);
      expect(lines[2].text, '');
      expect(lines[3].ms, 62050);
      expect(lines[3].text, 'Chorus line');
    });
  });

  group('DeezerClient', () {
    test('parses chart suggestions and contributor credits cleanly', () async {
      final mockClient = MockClient((req) async {
        if (req.url.path == '/chart/0/tracks') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 3135556,
                  'title': 'Harder, Better, Faster, Stronger',
                  'duration': 224,
                  'artist': {'name': 'Daft Punk'},
                  'album': {
                    'title': 'Discovery',
                    'cover_xl': 'https://cdn.example/xl.jpg',
                  },
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/track/3135556') {
          return http.Response(
            jsonEncode({
              'id': 3135556,
              'title': 'Starboy',
              'duration': 230,
              'artist': {'name': 'The Weeknd'},
              'contributors': [
                {'name': 'The Weeknd'},
                {'name': 'Daft Punk'},
              ],
              'album': {
                'title': 'Starboy',
                'cover_big': 'https://cdn.example/big.jpg',
              },
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final deezer = DeezerClient(clientFactory: () => mockClient);
      final suggestions = await deezer.fetchSuggestions();
      expect(suggestions.length, 1);
      expect(suggestions.first.dz, 3135556);
      expect(suggestions.first.artist, 'Daft Punk');
      expect(suggestions.first.cover, 'https://cdn.example/xl.jpg');

      final track = await deezer.fetchTrack(3135556);
      expect(track.artist, 'The Weeknd, Daft Punk');
      expect(track.cover, 'https://cdn.example/big.jpg');
    });
  });

  group('InnerTubeStreamResolver', () {
    test('prefers highest-bitrate audio/mp4 adaptiveFormat', () async {
      final mockClient = MockClient((req) async {
        expect(req.url.path, '/youtubei/v1/player');
        return http.Response(
          jsonEncode({
            'playabilityStatus': {'status': 'OK'},
            'streamingData': {
              'adaptiveFormats': [
                {
                  'itag': 139,
                  'mimeType': 'audio/mp4; codecs="mp4a.40.5"',
                  'bitrate': 49913,
                  'contentLength': '1200000',
                  'url': 'https://rr1.googlevideo.com/low',
                },
                {
                  'itag': 140,
                  'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                  'bitrate': 130350,
                  'contentLength': '3290486',
                  'url': 'https://rr1.googlevideo.com/high',
                },
                {
                  'itag': 251,
                  'mimeType': 'audio/webm; codecs="opus"',
                  'bitrate': 138000,
                  'contentLength': '3400000',
                  'url': 'https://rr1.googlevideo.com/opus',
                },
              ],
            },
          }),
          200,
        );
      });

      final resolver = InnerTubeStreamResolver(clientFactory: () => mockClient);
      final stream = await resolver.resolveAudio('fHI8X4OXluQ');
      expect(stream.url, 'https://rr1.googlevideo.com/high');
      expect(stream.ext, 'm4a');
      expect(stream.contentLength, 3290486);
    });
  });

  group('LocalMusicBackend chunked downloads', () {
    test('downloads audio across multiple 512KB Range chunks and verifies bytes',
        () async {
      final totalPayload = List<int>.generate(
        512 * 1024 + 12345,
        (i) => i % 251,
      );
      final seenRanges = <String>[];

      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/player') {
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 128000,
                    'contentLength': '${totalPayload.length}',
                    'url': 'https://rr1.googlevideo.com/audio',
                  },
                ],
              },
            }),
            200,
          );
        }
        if (req.url.host == 'rr1.googlevideo.com') {
          final range = req.headers['Range'] ?? '';
          seenRanges.add(range);
          final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
          expect(m, isNotNull);
          final start = int.parse(m!.group(1)!);
          final end = int.parse(m.group(2)!).clamp(0, totalPayload.length - 1);
          final slice = totalPayload.sublist(start, end + 1);
          return http.Response.bytes(
            slice,
            206,
            headers: {
              'content-range': 'bytes $start-$end/${totalPayload.length}',
            },
          );
        }
        return http.Response('not found', 404);
      });

      final tempDir = await Directory.systemTemp.createTemp('songnest_dl_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final backend = LocalMusicBackend(
        clientFactory: () => mockClient,
        documentsDirProvider: () async => tempDir,
      );

      final result = await backend.downloadAudioToDir(
        jobId: 1,
        dz: 42,
        videoId: 'vid12345678',
        musicDir: tempDir,
      );

      expect(seenRanges.length, 2);
      expect(seenRanges[0], 'bytes=0-524287');
      expect(seenRanges[1], 'bytes=524288-${totalPayload.length - 1}');
      expect(result.ext, 'm4a');
      expect(await result.file.readAsBytes(), totalPayload);
    });

    test('falls back to &range= query param and next InnerTube client on 403',
        () async {
      final payload = List<int>.generate(4096, (i) => (i * 7) % 256);
      var playerCalls = 0;
      var queryFallbackTried = false;

      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/player') {
          playerCalls++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final clientName =
              ((body['context'] as Map)['client'] as Map)['clientName'] as String;
          final url = clientName == 'ANDROID_VR'
              ? 'https://blocked.googlevideo.com/audio'
              : 'https://working.googlevideo.com/audio';
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 128000,
                    'contentLength': '${payload.length}',
                    'url': url,
                  },
                ],
              },
            }),
            200,
          );
        }
        if (req.url.host == 'blocked.googlevideo.com') {
          if (req.url.queryParameters.containsKey('range')) {
            queryFallbackTried = true;
          }
          return http.Response('forbidden', 403);
        }
        if (req.url.host == 'working.googlevideo.com') {
          return http.Response.bytes(
            payload,
            206,
            headers: {
              'content-range': 'bytes 0-${payload.length - 1}/${payload.length}',
            },
          );
        }
        return http.Response('not found', 404);
      });

      final tempDir = await Directory.systemTemp.createTemp('songnest_fb_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final backend = LocalMusicBackend(
        clientFactory: () => mockClient,
        documentsDirProvider: () async => tempDir,
      );

      final result = await backend.downloadAudioToDir(
        jobId: 2,
        dz: 99,
        videoId: 'vidfallback',
        musicDir: tempDir,
      );

      expect(queryFallbackTried, isTrue);
      expect(playerCalls, 2);
      expect(await result.file.readAsBytes(), payload);
    });

    test('deletes temporary partial file when download fails', () async {
      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/player') {
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 128000,
                    'contentLength': '1024',
                    'url': 'https://err.googlevideo.com/audio',
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('server error', 500);
      });

      final tempDir = await Directory.systemTemp.createTemp('songnest_err_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final backend = LocalMusicBackend(
        clientFactory: () => mockClient,
        documentsDirProvider: () async => tempDir,
      );

      await expectLater(
        () => backend.downloadAudioToDir(
          jobId: 3,
          dz: 77,
          videoId: 'viderr00001',
          musicDir: tempDir,
        ),
        throwsA(isA<Exception>()),
      );

      final leftover = tempDir.listSync();
      expect(leftover, isEmpty);
    });
  });
}
