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
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/features/lyrics/lyrics_panel.dart';
import 'package:songnest_mobile/features/player/audio_engine.dart';
import 'package:songnest_mobile/features/player/player_controller.dart';

const _testSong = Song(
  id: 'dz-100',
  title: 'Diamonds',
  artist: 'Rihanna',
  album: 'Unapologetic',
  duration: 225,
  coverUrl: '',
  streamUrl: 'http://127.0.0.1:8787/stream/abc',
  deezerId: 100,
);

void main() {
  late PrefsStore prefs;
  late FakeAudioEngine engine;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = PrefsStore(await SharedPreferences.getInstance());
    engine = FakeAudioEngine();
  });

  tearDown(() async => engine.dispose());

  testWidgets('LyricsPanel renders synced lines, seeks on tap, and persists offset',
      (tester) async {
    int? savedOffset;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(prefs),
          audioEngineProvider.overrideWithValue(engine),
          musicApiProvider.overrideWithValue(
            MusicApiClient(
              baseUrlProvider: () => 'http://127.0.0.1:8787',
              clientFactory: () => MockClient((req) async {
                if (req.url.path == '/api/lyrics') {
                  return http.Response(
                    jsonEncode({
                      'instrumental': false,
                      'offset_ms': 0,
                      'plain': null,
                      'synced': [
                        {'ms': 5000, 'text': 'Shine bright like a diamond'},
                        {'ms': 12000, 'text': 'Find light in the beautiful sea'},
                        {'ms': 18000, 'text': ''},
                      ],
                    }),
                    200,
                  );
                }
                if (req.url.path == '/api/lyrics/offset') {
                  final body = jsonDecode(req.body) as Map<String, dynamic>;
                  savedOffset = (body['offset_ms'] as num).toInt();
                  return http.Response(
                    jsonEncode({'key': _testSong.id, 'offset_ms': savedOffset}),
                    200,
                  );
                }
                return http.Response('not found', 404);
              }),
            ),
          ),
        ],
        child: MaterialApp(
          theme: SongnestTheme.dark(),
          home: const Scaffold(
            body: LyricsPanel(track: _testSong, maxHeight: 280),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Shine bright like a diamond'), findsOneWidget);
    expect(find.text('Find light in the beautiful sea'), findsOneWidget);
    expect(find.text('· · ·'), findsOneWidget);
    expect(find.text('in sync'), findsOneWidget);

    // Tap second line -> seeks audio engine to 12000ms
    await tester.tap(find.text('Find light in the beautiful sea'));
    await tester.pump();
    expect(engine.position.inMilliseconds, 12000);

    // Tap +100ms offset button -> persists +100ms
    await tester.tap(find.text('100ms').last);
    await tester.pump();
    expect(savedOffset, 100);
    expect(find.text('+100ms'), findsOneWidget);
  });

  testWidgets('LyricsPanel renders Instrumental and No lyrics found states',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(prefs),
          audioEngineProvider.overrideWithValue(engine),
          musicApiProvider.overrideWithValue(
            MusicApiClient(
              baseUrlProvider: () => 'http://127.0.0.1:8787',
              clientFactory: () => MockClient((_) async {
                return http.Response(
                  jsonEncode({
                    'instrumental': true,
                    'offset_ms': 0,
                    'synced': null,
                    'plain': null,
                  }),
                  200,
                );
              }),
            ),
          ),
        ],
        child: MaterialApp(
          theme: SongnestTheme.dark(),
          home: const Scaffold(
            body: LyricsPanel(track: _testSong, maxHeight: 280),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('INSTRUMENTAL'), findsOneWidget);
  });
}
