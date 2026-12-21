import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/app/toast_controller.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/features/library/download_queue_controller.dart';
import 'package:songnest_mobile/shared/widgets/song_card.dart';

void main() {
  late PrefsStore prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = PrefsStore(await SharedPreferences.getInstance());
  });

  test('downloadSong tracks progress and marks done on completion', () async {
    var polls = 0;
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        musicApiProvider.overrideWithValue(
          MusicApiClient(
            baseUrlProvider: () => 'http://127.0.0.1:8787',
            clientFactory: () => MockClient((req) async {
              if (req.url.path == '/api/enqueue') {
                return http.Response(jsonEncode({'job': 9}), 200);
              }
              polls++;
              return http.Response(
                jsonEncode([
                  {
                    'id': 9,
                    'deezer_id': 123,
                    'video_id': 'vid',
                    'status': polls == 1 ? 'active' : 'done',
                    'progress': polls == 1 ? 45 : 100,
                    'error': '',
                  }
                ]),
                200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(downloadQueueProvider.notifier)
      ..spacing = Duration.zero
      ..pollInterval = const Duration(milliseconds: 5);

    int? completedDz;
    await ctrl.downloadSong(
      123,
      'sug-dz:123',
      onDownloaded: (dz) async => completedDz = dz,
    );

    expect(completedDz, 123);
    expect(ctrl.entryFor('sug-dz:123').state, DlState.done);
    expect(ctrl.entryFor('sug-dz:123').progress, 100);
  });

  test('409 already in library is treated as success', () async {
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        musicApiProvider.overrideWithValue(
          MusicApiClient(
            baseUrlProvider: () => 'http://127.0.0.1:8787',
            clientFactory: () =>
                MockClient((_) async => http.Response('already in library', 409)),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(downloadQueueProvider.notifier)
      ..spacing = Duration.zero;
    var called = false;
    await ctrl.downloadSong(
      55,
      'k',
      onDownloaded: (_) async => called = true,
    );

    expect(called, isTrue);
    expect(ctrl.entryFor('k').state, DlState.done);
  });

  test('rate-limit error triggers 5-minute cooldown toast', () async {
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        musicApiProvider.overrideWithValue(
          MusicApiClient(
            baseUrlProvider: () => 'http://127.0.0.1:8787',
            clientFactory: () => MockClient((req) async {
              if (req.url.path == '/api/enqueue') {
                return http.Response(jsonEncode({'job': 1}), 200);
              }
              return http.Response(
                jsonEncode([
                  {
                    'id': 1,
                    'deezer_id': 7,
                    'video_id': '',
                    'status': 'error',
                    'progress': 0,
                    'error': 'HTTP 429 rate limit exceeded',
                  }
                ]),
                200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(downloadQueueProvider.notifier)
      ..spacing = Duration.zero
      ..pollInterval = const Duration(milliseconds: 5);

    await ctrl.downloadSong(7, 'k1', onDownloaded: (_) async {});
    expect(ctrl.entryFor('k1').state, DlState.error);

    // Next attempt hits cooldown immediately without enqueuing.
    await ctrl.downloadSong(8, 'k2', onDownloaded: (_) async {});
    expect(
      container.read(toastProvider)?.message,
      contains('Downloads paused (rate limited)'),
    );
    expect(ctrl.entryFor('k2').state, DlState.idle);
  });
}
