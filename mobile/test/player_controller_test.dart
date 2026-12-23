import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/features/player/audio_engine.dart';
import 'package:songnest_mobile/features/player/player_controller.dart';

Song _song(String id, {int? dz, String stream = 'http://127.0.0.1:8787/track/1'}) =>
    Song(
      id: id,
      title: 'Track $id',
      artist: 'Artist',
      album: 'Album',
      duration: 200,
      coverUrl: '',
      streamUrl: stream,
      deezerId: dz,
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

  test('planLibraryTracks handles sequential, repeat all, repeat one, and shuffle',
      () {
    final lib = [_song('db-1'), _song('db-2'), _song('db-3'), _song('db-4')];

    expect(
      planLibraryTracks(lib[1], lib, false, RepeatMode.off),
      ['db-3', 'db-4'],
    );
    expect(
      planLibraryTracks(lib[1], lib, false, RepeatMode.all),
      ['db-3', 'db-4', 'db-1', 'db-2'],
    );
    expect(
      planLibraryTracks(lib[1], lib, false, RepeatMode.one),
      isEmpty,
    );
    final shuffled = planLibraryTracks(
      lib[0],
      lib,
      true,
      RepeatMode.off,
      random: math.Random(42),
    );
    expect(shuffled, hasLength(3));
    expect(shuffled, isNot(contains('db-1')));
  });

  test('PlayerController plays library, enqueues, reorders, and restarts on prev > 3s',
      () async {
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        audioEngineProvider.overrideWithValue(engine),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(playerProvider.notifier);
    final lib = [_song('db-1'), _song('db-2'), _song('db-3')];
    ctrl.setLibrary(lib);
    ctrl.playTrack(lib[0]);

    expect(container.read(playerProvider).currentTrack?.id, 'db-1');
    expect(container.read(playerProvider).upNextIds, ['db-2', 'db-3']);

    // Enqueue two songs and reorder them
    final q1 = _song('dz-10', dz: 10);
    final q2 = _song('dz-20', dz: 20);
    ctrl.enqueue(q1);
    ctrl.enqueue(q2);
    expect(container.read(playerProvider).pendingQueueIds, ['dz-10', 'dz-20']);

    ctrl.setQueueOrder([q2, q1]);
    expect(container.read(playerProvider).pendingQueueIds, ['dz-20', 'dz-10']);

    // Next advances into explicit queue first
    ctrl.next(manual: true);
    expect(container.read(playerProvider).currentTrack?.id, 'dz-20');

    // prev() when position > 3s seeks to 0 instead of switching tracks
    engine.setFakePosition(const Duration(seconds: 12));
    ctrl.prev();
    expect(engine.position, Duration.zero);
    expect(container.read(playerProvider).currentTrack?.id, 'dz-20');

    // Cycle repeat off -> all -> one -> off
    ctrl.cycleRepeat();
    expect(container.read(playerProvider).repeat, RepeatMode.all);
    ctrl.cycleRepeat();
    expect(container.read(playerProvider).repeat, RepeatMode.one);
    ctrl.cycleRepeat();
    expect(container.read(playerProvider).repeat, RepeatMode.off);
  });

  test('playDz resolves stream optimistically and rolls back placeholder on error',
      () async {
    var shouldFail = false;
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        audioEngineProvider.overrideWithValue(engine),
        musicApiProvider.overrideWithValue(
          MusicApiClient(
            baseUrlProvider: () => 'http://127.0.0.1:8787',
            clientFactory: () => MockClient((req) async {
              if (shouldFail) return http.Response('not found', 404);
              return http.Response(
                jsonEncode({
                  'dz': 99,
                  'title': 'Diamonds',
                  'artist': 'Rihanna',
                  'album': 'Unapologetic',
                  'duration': 225,
                  'cover': '',
                  'video_id': 'vid99',
                  'stream': '/stream/vid99',
                }),
                200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(playerProvider.notifier);
    final hint = _song('dz-99', dz: 99, stream: '');
    await ctrl.playDz(99, hint: hint);
    expect(container.read(playerProvider).currentTrack?.streamUrl,
        'http://127.0.0.1:8787/stream/vid99');

    shouldFail = true;
    await ctrl.playDz(555, hint: _song('dz-555', dz: 555, stream: ''));
    // Failed transient placeholder rolled back to previous playing song!
    expect(container.read(playerProvider).currentTrack?.id, 'dz-99');
    expect(container.read(playerProvider).resolving, isFalse);
  });

  test('stream error recovery re-resolves a fresh stream URL without looping',
      () async {
    var resolveCount = 0;
    final seenFreshFlags = <bool>[];
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        audioEngineProvider.overrideWithValue(engine),
        musicApiProvider.overrideWithValue(
          MusicApiClient(
            baseUrlProvider: () => 'http://127.0.0.1:8787',
            clientFactory: () => MockClient((req) async {
              if (!req.url.path.contains('/api/resolve')) {
                return http.Response('[]', 200);
              }
              resolveCount++;
              seenFreshFlags.add(req.url.queryParameters['fresh'] == '1');
              return http.Response(
                jsonEncode({
                  'dz': 99,
                  'title': 'Diamonds',
                  'artist': 'Rihanna',
                  'album': 'Unapologetic',
                  'duration': 225,
                  'cover': '',
                  'video_id': 'vid$resolveCount',
                  'stream': '/stream/vid$resolveCount',
                }),
                200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(playerProvider.notifier);
    await ctrl.playDz(99, hint: _song('dz-99', dz: 99, stream: ''));
    expect(engine.lastLoaded?.streamUrl, 'http://127.0.0.1:8787/stream/vid1');

    // Simulate a mid-stream HTTP 403 error at 15s.
    engine.setFakePosition(const Duration(seconds: 15));
    engine.emitError('HttpDataSourceException: Response code: 403');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(resolveCount, 2);
    expect(seenFreshFlags, [false, true]);
    expect(engine.lastLoaded?.streamUrl, 'http://127.0.0.1:8787/stream/vid2');
    expect(engine.position, const Duration(seconds: 15));

    // A second error does not loop infinitely; it surfaces the error cleanly.
    engine.emitError('HttpDataSourceException: Response code: 403');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(resolveCount, 2);
    expect(container.read(playerProvider).error, isNotNull);
  });
}
