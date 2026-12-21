import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/app/toast_controller.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/features/library/music_data_controller.dart';

void main() {
  late PrefsStore prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = PrefsStore(await SharedPreferences.getInstance());
  });

  test('deleteSong hides immediately and Undo cancels hard delete', () async {
    var deleteCalled = false;
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        musicApiProvider.overrideWithValue(
          MusicApiClient(
            baseUrlProvider: () => 'http://127.0.0.1:8787',
            clientFactory: () => MockClient((req) async {
              if (req.method == 'DELETE' && req.url.path == '/api/track/1') {
                deleteCalled = true;
                return http.Response('', 204);
              }
              if (req.url.path == '/api/library') {
                return http.Response(
                  jsonEncode([
                    {
                      'id': 1,
                      'title': 'Diamonds',
                      'artist': 'Rihanna',
                      'album': 'Unapologetic',
                      'duration': 225,
                      'cover': '',
                      'cover_url': '',
                      'stream': '/track/1',
                      'deezer_id': 99,
                    }
                  ]),
                  200,
                );
              }
              if (req.url.path == '/api/suggest' ||
                  req.url.path == '/api/likes') {
                return http.Response('[]', 200);
              }
              if (req.url.path == '/api/library/refresh-artists') {
                return http.Response(
                    jsonEncode({'tracks_updated': 0, 'likes_updated': 0}), 200);
              }
              return http.Response(
                jsonEncode({
                  'backend': 'songnestpy',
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
    );
    addTearDown(container.dispose);

    final ctrl = container.read(musicDataProvider.notifier)
      ..deleteUndoDuration = const Duration(milliseconds: 60);
    await ctrl.refreshLibrary();
    expect(container.read(musicDataProvider).visibleLibrary, hasLength(1));

    final song = container.read(musicDataProvider).visibleLibrary.first;
    ctrl.deleteSong(song);

    // Immediately hidden from visible library while toast with Undo is shown.
    expect(container.read(musicDataProvider).visibleLibrary, isEmpty);
    final toast = container.read(toastProvider);
    expect(toast?.message, 'Deleted Diamonds');
    expect(toast?.onUndo, isNotNull);

    // Tap Undo before timer fires -> song restored, DELETE never sent.
    toast!.onUndo!();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(deleteCalled, isFalse);
    expect(container.read(musicDataProvider).visibleLibrary, hasLength(1));
  });

  test('toggleLike updates optimistically even if server fails', () async {
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        musicApiProvider.overrideWithValue(
          MusicApiClient(
            baseUrlProvider: () => 'http://127.0.0.1:8787',
            clientFactory: () => MockClient((_) async => http.Response('', 500)),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    const song = Song(
      id: 'dz-77',
      title: 'Solo',
      artist: 'Myles Smith',
      album: 'Behind',
      duration: 199,
      coverUrl: '',
      streamUrl: '',
      deezerId: 77,
    );
    await container.read(musicDataProvider.notifier).toggleLike(song);
    expect(container.read(musicDataProvider).isLiked(song), isTrue);
  });
}
