import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/features/library/downloaded_songs_view.dart';
import 'package:songnest_mobile/features/library/library_bento_grid.dart';
import 'package:songnest_mobile/main.dart';

Song _fakeSong(int i, {String? artist, String? album, String? title}) => Song(
      id: 'db-$i',
      title: title ?? 'Track $i',
      artist: artist ?? 'Artist ${i % 12}',
      album: album ?? 'Album ${i % 6}',
      duration: 180,
      coverUrl: '',
      streamUrl: '',
    );

LibraryBentoItem _fakeBento(String id, int count) => LibraryBentoItem(
      id: id,
      title: id,
      subtitle: '$count songs',
      songCount: count,
      artwork: const SizedBox.shrink(),
      onTap: () {},
    );

void main() {
  test('bentoSpanForSongCount and buildBentoRows vary card sizes by song count',
      () {
    expect(bentoSpanForSongCount(40), BentoTileSpan.heroWide);
    expect(bentoSpanForSongCount(15), BentoTileSpan.tall);
    expect(bentoSpanForSongCount(4), BentoTileSpan.square);

    final rows = buildBentoRows([
      _fakeBento('downloads', 36), // heroWide
      _fakeBento('chill', 14), // tall
      _fakeBento('gym', 5), // square
      _fakeBento('study', 3), // square
    ]);

    expect(rows.length, 2);
    expect(rows[0], isA<BentoHeroWideRow>());
    expect(rows[1], isA<BentoAsymmetricRow>());

    // Even when all playlists are small (<10), the largest is promoted for variety.
    final smallRows = buildBentoRows([
      _fakeBento('a', 6),
      _fakeBento('b', 2),
      _fakeBento('c', 1),
    ]);
    expect(smallRows.first, isA<BentoHeroWideRow>());
    expect((smallRows.first as BentoHeroWideRow).item.id, 'a');
  });

  test('Downloaded Songs grouping handles 1,000+ songs cleanly by artist, album, and A-Z',
      () {
    final songs = [
      for (var i = 0; i < 1000; i++)
        _fakeSong(
          i,
          title: i == 0 ? '123 Intro' : '${String.fromCharCode(65 + (i % 26))} Song $i',
          artist: 'Artist ${i % 20}',
          album: i % 5 == 0 ? '' : 'Album ${i % 10}',
        ),
    ];

    final byArtist = groupSongsByArtist(songs);
    expect(byArtist.length, 20);
    expect(byArtist.first.songs.length, 50);

    final byAlbum = groupSongsByAlbum(songs);
    expect(byAlbum.any((b) => b.title == 'Singles'), isTrue);
    expect(
      byAlbum.fold<int>(0, (acc, b) => acc + b.songs.length),
      equals(1000),
    );

    final letters = availableInitialLetters(songs, LibrarySort.title);
    expect(letters.first, 'A');
    expect(letters.last, '#');
  });

  testWidgets(
      'Library grid view persists across tab switches and Home header has no Search icon',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'songnest-onboarding-done-v1': true,
    });
    final prefs = PrefsStore(await SharedPreferences.getInstance());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(prefs),
          musicApiProvider.overrideWithValue(
            MusicApiClient(
              baseUrlProvider: () => 'http://127.0.0.1:8787',
              clientFactory: () => MockClient((_) async {
                return http.Response(
                  jsonEncode({
                    'backend': 'songnestpy',
                    'authed': false,
                    'yt_dlp': '2026.08.19',
                    'queue_depth': 0,
                    'cooldown_secs': 0,
                  }),
                  200,
                );
              }),
            ),
          ),
        ],
        child: const SongnestApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Switch to Library tab and verify Library header keeps its Search icon.
    await tester.tap(find.text('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Your Library'), findsOneWidget);
    expect(find.byTooltip('Search'), findsOneWidget);

    // Toggle Library to Grid View.
    await tester.tap(find.byTooltip('Grid view'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(prefs.getLibraryGridMode(), isTrue);
    expect(find.byType(LibraryBentoGrid), findsOneWidget);

    // Switch away to Home — verify Home has no header Search button.
    await tester.tap(find.text('Home'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Search'), findsNothing);

    // Switch back to Library — Grid View MUST still be active!
    await tester.tap(find.text('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LibraryBentoGrid), findsOneWidget);
    expect(find.byTooltip('List view'), findsOneWidget);
  });
}
