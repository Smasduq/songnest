import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/local/deezer_client.dart';
import 'package:songnest_mobile/core/local/lrc_parser.dart';
import 'package:songnest_mobile/core/local/spotify_importer.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/features/lyrics/lyrics_panel.dart';
import 'package:songnest_mobile/features/player/audio_engine.dart';
import 'package:songnest_mobile/features/player/player_controller.dart';

void main() {
  group('Lyrics matching improvements', () {
    test('primaryArtistOf strips collaborations cleanly', () {
      expect(primaryArtistOf('The Weeknd, Playboi Carti'), 'The Weeknd');
      expect(primaryArtistOf('Burna Boy & Ed Sheeran'), 'Burna Boy');
      expect(primaryArtistOf('Drake feat. Rihanna'), 'Drake');
    });

    test('scoreLrclibCandidate tolerates YouTube duration drift and prefers synced',
        () {
      final plainExact = {
        'trackName': 'Timeless',
        'artistName': 'The Weeknd',
        'duration': 256,
        'plainLyrics': 'Ever since I was a jit',
        'syncedLyrics': '',
        'instrumental': false,
      };
      final syncedSlightlyOff = {
        'trackName': 'Timeless',
        'artistName': 'The Weeknd',
        'duration': 263, // +7s YouTube audio difference
        'plainLyrics': 'Ever since I was a jit',
        'syncedLyrics': '[00:12.00]Ever since I was a jit',
        'instrumental': false,
      };
      final wrongArtist = {
        'trackName': 'Timeless',
        'artistName': 'Taylor Swift',
        'duration': 256,
        'syncedLyrics': '[00:12.00]Wrong song',
        'instrumental': false,
      };

      final sPlain = scoreLrclibCandidate(
        candidate: plainExact,
        wantedTitle: 'Timeless (feat. Playboi Carti)',
        wantedArtist: 'The Weeknd, Playboi Carti',
        durationSecs: 256,
      );
      final sSynced = scoreLrclibCandidate(
        candidate: syncedSlightlyOff,
        wantedTitle: 'Timeless (feat. Playboi Carti)',
        wantedArtist: 'The Weeknd, Playboi Carti',
        durationSecs: 256,
      );
      final sWrong = scoreLrclibCandidate(
        candidate: wrongArtist,
        wantedTitle: 'Timeless (feat. Playboi Carti)',
        wantedArtist: 'The Weeknd, Playboi Carti',
        durationSecs: 256,
      );

      expect(sSynced, greaterThan(sPlain));
      expect(sSynced, greaterThan(80));
      expect(sWrong, lessThan(0));
    });
  });

  group('LyricsPanel real-time sync across >1.2s jumps', () {
    testWidgets('highlights immediately when opened or seeked mid-song',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = PrefsStore(await SharedPreferences.getInstance());
      final fakeEngine = FakeAudioEngine();

      const track = Song(
        id: 'dz-100',
        title: 'Blinding Lights',
        artist: 'The Weeknd',
        album: 'After Hours',
        duration: 200,
        coverUrl: '',
        streamUrl: 'file:///tmp/test.m4a',
        deezerId: 100,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsStoreProvider.overrideWithValue(prefs),
            audioEngineProvider.overrideWithValue(fakeEngine),
            musicApiProvider.overrideWithValue(
              MusicApiClient(
                baseUrlProvider: () => 'http://127.0.0.1:8787',
                clientFactory: () => MockClient((req) async {
                  if (req.url.path == '/api/lyrics') {
                    return http.Response(
                      jsonEncode({
                        'synced': [
                          {'ms': 1000, 'text': 'Line one'},
                          {'ms': 25000, 'text': 'Line two at 25s'},
                          {'ms': 55000, 'text': 'Line three at 55s'},
                        ],
                        'instrumental': false,
                        'offset_ms': 0,
                      }),
                      200,
                    );
                  }
                  return http.Response('{}', 200);
                }),
              ),
            ),
          ],
          child: MaterialApp(
            theme: SongnestTheme.dark(palette: SongnestPalette.sunsetCoral),
            home: const Scaffold(
              body: LyricsPanel(track: track, large: true),
            ),
          ),
        ),
      );

      // Simulate playback already at 30 seconds (>1.2s jump from 0!)
      fakeEngine.setFakePosition(const Duration(seconds: 30));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Line two at 25s'), findsOneWidget);

      // Jump forward to 60s (>1.2s jump) -> must immediately sync to Line three
      fakeEngine.setFakePosition(const Duration(seconds: 60));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Line three at 55s'), findsOneWidget);
    });
  });

  group('SpotifyImporter >100 track pagination', () {
    test('paginates Pathfinder v2 past 100 tracks cleanly', () async {
      final embedTracks = List.generate(
        100,
        (i) => {
          'title': 'Song $i',
          'subtitle': 'Artist $i',
          'duration': 180000,
          'uri': 'spotify:track:id$i',
        },
      );
      final embedJson = jsonEncode({
        'props': {
          'pageProps': {
            'state': {
              'settings': {
                'session': {'accessToken': 'anon-token-xyz'},
              },
              'data': {
                'entity': {
                  'name': 'Big Playlist',
                  'coverArt': {
                    'sources': [
                      {'url': 'https://img.example/cover.jpg'},
                    ],
                  },
                  'trackList': embedTracks,
                },
              },
            },
          },
        },
      });
      final embedHtml =
          '<html><script id="__NEXT_DATA__" type="application/json">$embedJson</script></html>';

      final mockHttp = MockClient((req) async {
        if (req.url.host == 'open.spotify.com' &&
            req.url.path.startsWith('/embed/playlist/')) {
          return http.Response(embedHtml, 200);
        }
        if (req.url.host == 'api-partner.spotify.com') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final offset = (body['variables']['offset'] as num).toInt();
          final remaining = (145 - offset).clamp(0, 100);
          final items = List.generate(
            remaining,
            (i) => {
              'itemV2': {
                'data': {
                  'name': 'Song ${offset + i}',
                  'uri': 'spotify:track:id${offset + i}',
                  'trackDuration': {'totalMilliseconds': 195000},
                  'artists': {
                    'items': [
                      {
                        'profile': {'name': 'Artist ${offset + i}'},
                      },
                    ],
                  },
                },
              },
            },
          );
          return http.Response(
            jsonEncode({
              'data': {
                'playlistV2': {
                  'content': {
                    'totalCount': 145,
                    'items': items,
                  },
                },
              },
            }),
            200,
          );
        }
        if (req.url.host == 'api.deezer.com') {
          final q = req.url.queryParameters['q'] ?? '';
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': q.hashCode.abs() + 1,
                  'title': q.split(' ').skip(2).join(' '),
                  'duration': 185,
                  'artist': {'name': q.split(' ').take(2).join(' ')},
                  'album': {'title': 'Alb', 'cover_big': ''},
                },
              ],
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final deezer = DeezerClient(clientFactory: () => mockHttp);
      final importer = SpotifyImporter(
        deezer: deezer,
        clientFactory: () => mockHttp,
      );
      final res = await importer.previewFromUrl(
        'https://open.spotify.com/playlist/37i9dQZF1DX5Ejj0EkURtP',
      );
      expect(res.totalTracks, 145);
      expect(res.truncated, isFalse);
      expect(res.totalInPlaylist, 145);
    });
  });
}
