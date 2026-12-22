import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songnest_mobile/core/local/deezer_client.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/shared/widgets/playlist_mosaic.dart';

void main() {
  test('DeezerClient parses featured playlists, albums, and artists', () async {
    final mock = MockClient((req) async {
      if (req.url.path == '/chart/0/playlists') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 908622995,
                'title': 'Afro Hits',
                'nb_tracks': 40,
                'picture_big': 'https://cdn.example/pl.jpg',
                'user': {'name': 'Deezer'},
              },
            ],
          }),
          200,
        );
      }
      if (req.url.path == '/search/artist') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 4050205,
                'name': 'The Weeknd',
                'nb_fan': 18000000,
                'nb_album': 42,
                'picture_big': 'https://cdn.example/artist.jpg',
              },
            ],
          }),
          200,
        );
      }
      if (req.url.path == '/search/album') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 137217782,
                'title': 'After Hours',
                'nb_tracks': 14,
                'cover_big': 'https://cdn.example/album.jpg',
                'artist': {'id': 4050205, 'name': 'The Weeknd'},
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final deezer = DeezerClient(clientFactory: () => mock);
    final playlists = await deezer.fetchFeaturedPlaylists();
    expect(playlists.length, 1);
    expect(playlists.first.title, 'Afro Hits');
    expect(playlists.first.trackCount, 40);

    final artists = await deezer.searchArtists('The Weeknd');
    expect(artists.length, 1);
    expect(artists.first.name, 'The Weeknd');
    expect(artists.first.fans, 18000000);

    final albums = await deezer.searchAlbums('After Hours');
    expect(albums.length, 1);
    expect(albums.first.title, 'After Hours');
    expect(albums.first.artist, 'The Weeknd');
  });

  testWidgets('PlaylistMosaic renders empty gradient badge cleanly',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SongnestTheme.dark(palette: SongnestPalette.mintWave),
        home: const Scaffold(
          body: PlaylistMosaic(covers: [], size: 120),
        ),
      ),
    );
    expect(find.byType(PlaylistMosaic), findsOneWidget);
    expect(kHomeGenres.length, greaterThanOrEqualTo(6));
  });
}
