import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songnest_mobile/core/api/music_backend.dart';
import 'package:songnest_mobile/core/local/deezer_client.dart';
import 'package:songnest_mobile/core/local/innertube_resolver.dart';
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
}
