import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/models/music_models.dart';

void main() {
  group('MusicApiClient helpers', () {
    test('likeKeyFor and dzOf map dz- and db- songs accurately', () {
      const dzSong = Song(
        id: 'dz-12345',
        title: 'Diamonds',
        artist: 'Rihanna',
        album: 'Unapologetic',
        duration: 225,
        coverUrl: '',
        streamUrl: '',
        deezerId: 12345,
      );
      const dbSong = Song(
        id: 'db-7',
        title: 'Solo',
        artist: 'Myles Smith',
        album: 'Behind',
        duration: 199,
        coverUrl: '',
        streamUrl: '',
        deezerId: null,
      );

      expect(likeKeyFor(dzSong), 'dz:12345');
      expect(likeKeyFor(dbSong), 'db:7');
      expect(dzOf(dzSong), 12345);
      expect(dzOf(dbSong), isNull);
    });

    test('activeLyricIndex performs binary search accurately', () {
      const lines = [
        LyricLine(ms: 10000, text: 'Line 1'),
        LyricLine(ms: 20000, text: 'Line 2'),
        LyricLine(ms: 35000, text: 'Line 3'),
      ];
      expect(activeLyricIndex(lines, 0), -1);
      expect(activeLyricIndex(lines, 9999), -1);
      expect(activeLyricIndex(lines, 10000), 0);
      expect(activeLyricIndex(lines, 19999), 0);
      expect(activeLyricIndex(lines, 20000), 1);
      expect(activeLyricIndex(lines, 99000), 2);
    });

    test('formatTime handles edge cases and pads seconds', () {
      expect(formatTime(0), '0:00');
      expect(formatTime(-5), '0:00');
      expect(formatTime(double.nan), '0:00');
      expect(formatTime(65), '1:05');
      expect(formatTime(225.8), '3:45');
    });
  });

  group('MusicApiClient HTTP behavior', () {
    test('fetchLibrary maps cover_url and stream with baseUrl', () async {
      final api = MusicApiClient(
        baseUrlProvider: () => 'http://127.0.0.1:8787/',
        clientFactory: () => MockClient((req) async {
          expect(req.url.toString(), 'http://127.0.0.1:8787/api/library');
          return http.Response(
            jsonEncode([
              {
                'id': 3,
                'title': 'Diamonds',
                'artist': 'Rihanna',
                'album': 'Unapologetic',
                'duration': 225,
                'cover': 'https://cdn.example/art.jpg',
                'cover_url': '/cover/3',
                'stream': '/track/3',
                'deezer_id': 999,
              }
            ]),
            200,
          );
        }),
      );

      final songs = await api.fetchLibrary();
      expect(songs, hasLength(1));
      expect(songs.first.id, 'db-3');
      expect(songs.first.coverUrl, 'http://127.0.0.1:8787/cover/3');
      expect(songs.first.streamUrl, 'http://127.0.0.1:8787/track/3');
      expect(songs.first.deezerId, 999);
    });

    test('resolveTrack refuses 30s preview fallback', () async {
      final api = MusicApiClient(
        baseUrlProvider: () => 'http://127.0.0.1:8787',
        clientFactory: () => MockClient((_) async {
          return http.Response(
            jsonEncode({
              'dz': 42,
              'title': 'Song',
              'artist': 'Artist',
              'album': 'Album',
              'duration': 200,
              'cover': '',
              'video_id': '',
              'stream': '/stream/',
              'preview': true,
            }),
            200,
          );
        }),
      );

      await expectLater(
        () => api.resolveTrack(42),
        throwsA(isA<MusicApiException>()),
      );
    });

    test('enqueueDownload throws AlreadyInLibraryException on 409 already in library',
        () async {
      final api = MusicApiClient(
        baseUrlProvider: () => 'http://127.0.0.1:8787',
        clientFactory: () =>
            MockClient((_) async => http.Response('already in library', 409)),
      );

      await expectLater(
        () => api.enqueueDownload(101),
        throwsA(isA<AlreadyInLibraryException>()),
      );
    });

    test('enqueueDownload joins existing queued job on 409 already queued',
        () async {
      final api = MusicApiClient(
        baseUrlProvider: () => 'http://127.0.0.1:8787',
        clientFactory: () => MockClient((req) async {
          if (req.url.path == '/api/enqueue') {
            return http.Response('already queued', 409);
          }
          return http.Response(
            jsonEncode([
              {
                'id': 77,
                'deezer_id': 101,
                'video_id': 'abc',
                'status': 'active',
                'progress': 35,
                'error': '',
              }
            ]),
            200,
          );
        }),
      );

      expect(await api.enqueueDownload(101), 77);
    });

    test('fetchLyrics distinguishes lyrics_not_found from missing route',
        () async {
      const song = Song(
        id: 'dz-55',
        title: 'Track',
        artist: 'Artist',
        album: 'Album',
        duration: 180,
        coverUrl: '',
        streamUrl: '',
        deezerId: 55,
      );

      final notFoundApi = MusicApiClient(
        baseUrlProvider: () => 'http://127.0.0.1:8787',
        clientFactory: () => MockClient(
          (_) async => http.Response(
            jsonEncode({'error': 'lyrics_not_found'}),
            404,
          ),
        ),
      );

      await expectLater(
        () => notFoundApi.fetchLyrics(song),
        throwsA(
          isA<MusicApiException>()
              .having((e) => e.message, 'message', 'No lyrics found'),
        ),
      );
    });
  });
}
