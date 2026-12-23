import 'package:flutter_test/flutter_test.dart';
import 'package:songnest_mobile/core/local/spotify_importer.dart';
import 'package:songnest_mobile/core/models/music_models.dart';

void main() {
  group('SpotifyImporter', () {
    test('extracts playlist ID from URL and URI', () {
      expect(
        extractSpotifyPlaylistId(
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc',
        ),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(
        extractSpotifyPlaylistId('spotify:playlist:37i9dQZF1DXcBWIGoYBM5M'),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(
        extractSpotifyPlaylistId('https://open.spotify.com/track/12345'),
        isNull,
      );
    });

    test('parses embed __NEXT_DATA__ HTML', () {
      const html = '''
<html><body><script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":{"state":{"data":{"entity":{"name":"Chill Vibes","coverArt":{"sources":[{"url":"https://i.scdn.co/image/abc"}]},"trackList":[{"title":"Midnight City","subtitle":"M83","duration":243000,"uri":"spotify:track:1"}]}}}}}}</script></body></html>
''';
      final parsed = parseSpotifyEmbedHtml(html);
      expect(parsed.name, 'Chill Vibes');
      expect(parsed.coverUrl, 'https://i.scdn.co/image/abc');
      expect(parsed.truncated, isFalse);
      expect(parsed.tracks.length, 1);
      expect(parsed.tracks.first.title, 'Midnight City');
      expect(parsed.tracks.first.artist, 'M83');
      expect(parsed.tracks.first.duration, 243);
    });

    test('parses Exportify CSV with quoted fields', () {
      const csv = 'Track URI,Track Name,Artist Name(s),Album Name,Duration (ms)\n'
          'spotify:track:1,"Hello, World","Daft Punk, Pharrell",RAM,245000\n'
          'spotify:track:2,Nights,Frank Ocean,Blonde,307000\n';
      final tracks = parseCsvOrTextTracks(csv);
      expect(tracks.length, 2);
      expect(tracks[0].title, 'Hello, World');
      expect(tracks[0].artist, 'Daft Punk, Pharrell');
      expect(tracks[0].duration, 245);
      expect(tracks[1].title, 'Nights');
      expect(tracks[1].duration, 307);
    });

    test('parses plain text Artist - Title lines', () {
      const text = 'M83 - Midnight City\nFrank Ocean - Nights\n';
      final tracks = parseCsvOrTextTracks(text);
      expect(tracks.length, 2);
      expect(tracks[0].artist, 'M83');
      expect(tracks[0].title, 'Midnight City');
    });

    test('scores Deezer candidates accurately', () {
      const sp = SpotifyTrackInfo(
        title: 'Midnight City',
        artist: 'M83',
        duration: 243,
      );
      const good = SearchHit(
        dz: 1,
        title: 'Midnight City',
        artist: 'M83',
        album: "Hurry Up, We're Dreaming",
        duration: 244,
        cover: '',
      );
      const bad = SearchHit(
        dz: 2,
        title: 'Midnight City (Slowed + Reverb)',
        artist: 'Random Cover',
        album: 'Covers',
        duration: 310,
        cover: '',
      );
      expect(scoreDeezerCandidate(sp, good), greaterThan(scoreDeezerCandidate(sp, bad)));
      expect(scoreDeezerCandidate(sp, good), greaterThanOrEqualTo(90));
    });
  });
}
