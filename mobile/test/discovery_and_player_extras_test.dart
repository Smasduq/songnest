import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/core/local/storage_manager.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/features/player/audio_engine.dart';
import 'package:songnest_mobile/features/player/player_controller.dart';

void main() {
  test('StorageManager formats byte sizes accurately', () {
    expect(StorageManager.formatSize(0), '0 B');
    expect(StorageManager.formatSize(512), '512 B');
    expect(StorageManager.formatSize(2048), '2.0 KB');
    expect(StorageManager.formatSize(5 * 1024 * 1024), '5.0 MB');
  });

  test('PrefsStore persists and deduplicates recent search history', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PrefsStore(await SharedPreferences.getInstance());
    await prefs.addSearchHistory('Burna Boy');
    await prefs.addSearchHistory('The Weeknd');
    await prefs.addSearchHistory('burna boy');
    expect(prefs.getSearchHistory(), ['burna boy', 'The Weeknd']);

    await prefs.removeSearchHistory('The Weeknd');
    expect(prefs.getSearchHistory(), ['burna boy']);

    await prefs.clearSearchHistory();
    expect(prefs.getSearchHistory(), isEmpty);
  });

  test('Sleep timer end-of-track pauses playback on track completion',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PrefsStore(await SharedPreferences.getInstance());
    final fakeEngine = FakeAudioEngine();
    final container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        audioEngineProvider.overrideWithValue(fakeEngine),
      ],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(playerProvider.notifier);
    const track = Song(
      id: 'db-1',
      title: 'Midnight',
      artist: 'Artist',
      album: 'Album',
      duration: 180,
      coverUrl: '',
      streamUrl: 'file:///tmp/midnight.m4a',
    );
    ctrl.playTrack(track);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(fakeEngine.isPlaying, isTrue);

    ctrl.setSleepTimerEndOfTrack();
    expect(container.read(playerProvider).sleepTimerEndOfTrack, isTrue);

    fakeEngine.emitCompleted();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(fakeEngine.isPlaying, isFalse);
    expect(container.read(playerProvider).sleepTimerEndOfTrack, isFalse);
  });
}
