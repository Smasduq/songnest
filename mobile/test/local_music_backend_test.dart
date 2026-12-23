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
    test('prefers highest-bitrate audio/mp4 adaptiveFormat via VISIONOS and verifies probe',
        () async {
      final seenClients = <String>[];
      var probed = false;
      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/visitor_id') {
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'CgtTestVisitor123'},
            }),
            200,
          );
        }
        if (req.url.path == '/youtubei/v1/player') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final client = (body['context'] as Map)['client'] as Map;
          seenClients.add(client['clientName'] as String);
          expect(req.headers['X-Goog-Visitor-Id'], 'CgtTestVisitor123');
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
        }
        if (req.url.toString() == 'https://rr1.googlevideo.com/high' &&
            req.headers['Range'] == 'bytes=0-1') {
          probed = true;
          return http.Response.bytes([0, 1], 206);
        }
        return http.Response('not found', 404);
      });

      final resolver = InnerTubeStreamResolver(clientFactory: () => mockClient);
      final stream = await resolver.resolveAudio('fHI8X4OXluQ');
      expect(seenClients, ['VISIONOS']);
      expect(probed, isTrue);
      expect(stream.url, 'https://rr1.googlevideo.com/high');
      expect(stream.ext, 'm4a');
      expect(stream.contentLength, 3290486);
      expect(stream.clientName, 'VISIONOS');
      expect(stream.isHls, isFalse);
    });

    test('rejects 403 stream during live probe and falls over to IOS_PRODUCER',
        () async {
      final triedClients = <String>[];
      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/visitor_id') {
          return http.Response('{}', 200);
        }
        if (req.url.path == '/youtubei/v1/player') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final name =
              ((body['context'] as Map)['client'] as Map)['clientName'] as String;
          triedClients.add(name);
          final url = name == 'VISIONOS'
              ? 'https://dead.googlevideo.com/403'
              : 'https://live.googlevideo.com/ok';
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 128000,
                    'contentLength': '2048',
                    'url': url,
                  },
                ],
              },
            }),
            200,
          );
        }
        if (req.url.host == 'dead.googlevideo.com') {
          return http.Response('forbidden', 403);
        }
        if (req.url.host == 'live.googlevideo.com') {
          return http.Response.bytes([1, 2], 206);
        }
        return http.Response('not found', 404);
      });

      final resolver = InnerTubeStreamResolver(clientFactory: () => mockClient);
      final stream = await resolver.resolveAudio('dQw4w9WgXcQ');
      expect(triedClients, ['VISIONOS', 'IOS_PRODUCER']);
      expect(stream.clientName, 'IOS_PRODUCER');
      expect(stream.url, 'https://live.googlevideo.com/ok');
    });

    test('searchVideos parses InnerTube videoRenderer hits and skips livestreams',
        () async {
      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/visitor_id') {
          return http.Response('{}', 200);
        }
        if (req.url.path == '/youtubei/v1/search') {
          return http.Response(
            jsonEncode({
              'contents': {
                'twoColumnSearchResultsRenderer': {
                  'primaryContents': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'itemSectionRenderer': {
                            'contents': [
                              {
                                'videoRenderer': {
                                  'videoId': 'dQw4w9WgXcQ',
                                  'title': {
                                    'runs': [
                                      {'text': 'Rick Astley - Never Gonna Give You Up'},
                                    ],
                                  },
                                  'ownerText': {
                                    'runs': [
                                      {'text': 'Rick Astley'},
                                    ],
                                  },
                                  'lengthText': {'simpleText': '3:33'},
                                },
                              },
                              {
                                'videoRenderer': {
                                  'videoId': 'live1234567',
                                  'title': {'simpleText': '24/7 Live Radio'},
                                  'ownerText': {'simpleText': 'Radio'},
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final resolver = InnerTubeStreamResolver(clientFactory: () => mockClient);
      final hits = await resolver.searchVideos('rick astley');
      expect(hits, hasLength(1));
      expect(hits.first.videoId, 'dQw4w9WgXcQ');
      expect(hits.first.author, 'Rick Astley');
      expect(hits.first.durationSecs, 213);
    });
  });

  group('LocalMusicBackend chunked & HLS downloads', () {
    test('downloads audio across multiple 512KB Range chunks and verifies bytes',
        () async {
      final totalPayload = List<int>.generate(
        512 * 1024 + 12345,
        (i) => i % 251,
      );
      final seenDownloadRanges = <String>[];

      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/visitor_id') {
          return http.Response('{}', 200);
        }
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
          if (range != 'bytes=0-1') {
            seenDownloadRanges.add(range);
          }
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

      expect(seenDownloadRanges.length, 2);
      expect(seenDownloadRanges[0], 'bytes=0-524287');
      expect(seenDownloadRanges[1], 'bytes=524288-${totalPayload.length - 1}');
      expect(result.ext, 'm4a');
      expect(await result.file.readAsBytes(), totalPayload);
    });

    test('falls back to &range= query param and next InnerTube client on mid-download 403',
        () async {
      final payload = List<int>.generate(4096, (i) => (i * 7) % 256);
      var playerCalls = 0;
      var queryFallbackTried = false;

      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/visitor_id') {
          return http.Response('{}', 200);
        }
        if (req.url.path == '/youtubei/v1/player') {
          playerCalls++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final clientName =
              ((body['context'] as Map)['client'] as Map)['clientName'] as String;
          final url = clientName == 'VISIONOS'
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
          // Simulate URL passing initial 2-byte probe, then 403'ing on chunk download.
          if (req.headers['Range'] == 'bytes=0-1') {
            return http.Response.bytes(payload.sublist(0, 2), 206);
          }
          if (req.url.queryParameters.containsKey('range')) {
            queryFallbackTried = true;
          }
          return http.Response('forbidden', 403);
        }
        if (req.url.host == 'working.googlevideo.com') {
          if (req.headers['Range'] == 'bytes=0-1') {
            return http.Response.bytes(payload.sublist(0, 2), 206);
          }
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

    test('resolves HLS audio-only playlist and downloads all segments into .aac file',
        () async {
      final seg1 = List<int>.generate(512, (i) => (i + 1) % 256);
      final seg2 = List<int>.generate(768, (i) => (i * 3) % 256);

      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/visitor_id') {
          return http.Response('{}', 200);
        }
        if (req.url.path == '/youtubei/v1/player') {
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': const [],
                'hlsManifestUrl': 'https://manifest.googlevideo.com/master.m3u8',
              },
            }),
            200,
          );
        }
        if (req.url.toString() == 'https://manifest.googlevideo.com/master.m3u8') {
          return http.Response(
            '#EXTM3U\n'
            '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="234",NAME="English",DEFAULT=YES,URI="https://manifest.googlevideo.com/audio_234.m3u8"\n',
            200,
          );
        }
        if (req.url.toString() ==
            'https://manifest.googlevideo.com/audio_234.m3u8') {
          return http.Response(
            '#EXTM3U\n'
            '#EXTINF:5.0,\n'
            'https://rr1.googlevideo.com/seg1.aac\n'
            '#EXTINF:5.0,\n'
            'https://rr1.googlevideo.com/seg2.aac\n'
            '#EXT-X-ENDLIST\n',
            200,
          );
        }
        if (req.url.toString() == 'https://rr1.googlevideo.com/seg1.aac') {
          return http.Response.bytes(
            req.headers['Range'] == 'bytes=0-1' ? seg1.sublist(0, 2) : seg1,
            200,
          );
        }
        if (req.url.toString() == 'https://rr1.googlevideo.com/seg2.aac') {
          return http.Response.bytes(seg2, 200);
        }
        return http.Response('not found', 404);
      });

      final tempDir = await Directory.systemTemp.createTemp('songnest_hls_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final backend = LocalMusicBackend(
        clientFactory: () => mockClient,
        documentsDirProvider: () async => tempDir,
      );

      final result = await backend.downloadAudioToDir(
        jobId: 4,
        dz: 123,
        videoId: 'vidhls00001',
        musicDir: tempDir,
      );

      expect(result.ext, 'aac');
      expect(await result.file.readAsBytes(), [...seg1, ...seg2]);
    });

    test('deletes temporary partial file when download fails', () async {
      final mockClient = MockClient((req) async {
        if (req.url.path == '/youtubei/v1/visitor_id') {
          return http.Response('{}', 200);
        }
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
        if (req.url.host == 'err.googlevideo.com' &&
            req.headers['Range'] == 'bytes=0-1') {
          return http.Response.bytes([0, 1], 206);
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
