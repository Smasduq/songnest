import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/music_api_client.dart';
import '../core/api/music_backend.dart';
import '../core/artwork/artwork_color_extractor.dart';
import '../core/local/deezer_client.dart';
import '../core/local/local_database.dart';
import '../core/local/local_music_backend.dart';
import '../core/local/storage_manager.dart';
import '../core/models/music_models.dart';
import '../core/native/android_equalizer_channel.dart';
import '../core/native/native_backend_channel.dart';
import '../core/storage/prefs_store.dart';
import '../core/theme/songnest_theme.dart';

/// Must be overridden in `ProviderScope` at startup (or in tests).
final prefsStoreProvider = Provider<PrefsStore>(
  (ref) => throw UnimplementedError('prefsStoreProvider must be overridden'),
);

class BackendModeController extends Notifier<BackendMode> {
  @override
  BackendMode build() => ref.watch(prefsStoreProvider).getBackendMode();

  Future<void> setMode(BackendMode mode) async {
    if (state == mode) return;
    state = mode;
    await ref.read(prefsStoreProvider).setBackendMode(mode);
    unawaited(ref.read(serverHealthProvider.notifier).boot());
  }
}

final backendModeProvider =
    NotifierProvider<BackendModeController, BackendMode>(
  BackendModeController.new,
);

final localDbProvider = Provider<LocalMusicDatabase>(
  (ref) => LocalMusicDatabase(),
);

final deezerClientProvider = Provider<DeezerClient>(
  (ref) => DeezerClient(),
);

final localMusicBackendProvider = Provider<LocalMusicBackend>(
  (ref) => LocalMusicBackend(
    db: ref.watch(localDbProvider),
    deezer: ref.watch(deezerClientProvider),
  ),
);

/// Active music backend: defaults to the standalone on-device Dart engine so
/// the Android app works immediately with zero PC/server setup, and switches
/// to `MusicApiClient` when the user opts into Custom Server mode in Settings.
final musicApiProvider = Provider<MusicBackend>((ref) {
  final mode = ref.watch(backendModeProvider);
  if (mode == BackendMode.standalone) {
    return ref.watch(localMusicBackendProvider);
  }
  final prefs = ref.watch(prefsStoreProvider);
  return MusicApiClient(baseUrlProvider: prefs.getMusicServerUrl);
});

final artworkColorExtractorProvider = Provider<ArtworkColorExtractor>(
  (ref) => ArtworkColorExtractor(),
);

final nativeBackendChannelProvider = Provider<NativeBackendChannel>(
  (ref) => NativeBackendChannel(),
);

final nativeBackendStatusProvider = FutureProvider<NativeBackendStatus>(
  (ref) => ref.watch(nativeBackendChannelProvider).fetchStatus(),
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(prefsStoreProvider).getThemeMode();

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    await ref.read(prefsStoreProvider).setThemeMode(mode);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class AmoledModeController extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsStoreProvider).getAmoledMode();

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(prefsStoreProvider).setAmoledMode(enabled);
  }
}

final amoledModeProvider = NotifierProvider<AmoledModeController, bool>(
  AmoledModeController.new,
);

class ThemePaletteController extends Notifier<SongnestPalette> {
  @override
  SongnestPalette build() => ref.watch(prefsStoreProvider).getPalette();

  Future<void> setPalette(SongnestPalette palette) async {
    state = palette;
    await ref.read(prefsStoreProvider).setPalette(palette);
  }
}

final themePaletteProvider =
    NotifierProvider<ThemePaletteController, SongnestPalette>(
  ThemePaletteController.new,
);

class FontFamilyController extends Notifier<SongnestFont> {
  @override
  SongnestFont build() => ref.watch(prefsStoreProvider).getFont();

  Future<void> setFont(SongnestFont font) async {
    state = font;
    await ref.read(prefsStoreProvider).setFont(font);
  }
}

final fontFamilyProvider = NotifierProvider<FontFamilyController, SongnestFont>(
  FontFamilyController.new,
);

class HideLyricsSyncControlsController extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsStoreProvider).getHideLyricsSyncControls();

  Future<void> setHidden(bool hidden) async {
    state = hidden;
    await ref.read(prefsStoreProvider).setHideLyricsSyncControls(hidden);
  }
}

final hideLyricsSyncControlsProvider =
    NotifierProvider<HideLyricsSyncControlsController, bool>(
  HideLyricsSyncControlsController.new,
);

class LyricsSparklesController extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsStoreProvider).getLyricsSparkles();

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(prefsStoreProvider).setLyricsSparkles(enabled);
  }
}

final lyricsSparklesProvider =
    NotifierProvider<LyricsSparklesController, bool>(
  LyricsSparklesController.new,
);

class LyricsGlassBackgroundController extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsStoreProvider).getLyricsGlassBackground();

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(prefsStoreProvider).setLyricsGlassBackground(enabled);
  }
}

final lyricsGlassBackgroundProvider =
    NotifierProvider<LyricsGlassBackgroundController, bool>(
  LyricsGlassBackgroundController.new,
);

class OnboardingCompletedController extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsStoreProvider).getOnboardingCompleted();

  Future<void> setCompleted(bool completed) async {
    state = completed;
    await ref.read(prefsStoreProvider).setOnboardingCompleted(completed);
  }
}

final onboardingCompletedProvider =
    NotifierProvider<OnboardingCompletedController, bool>(
  OnboardingCompletedController.new,
);

class DynamicArtworkAccentController extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsStoreProvider).getDynamicArtworkAccent();

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(prefsStoreProvider).setDynamicArtworkAccent(enabled);
  }
}

final dynamicArtworkAccentProvider =
    NotifierProvider<DynamicArtworkAccentController, bool>(
  DynamicArtworkAccentController.new,
);

class PlayfulMotionController extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsStoreProvider).getPlayfulMotion();

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(prefsStoreProvider).setPlayfulMotion(enabled);
  }
}

final playfulMotionProvider = NotifierProvider<PlayfulMotionController, bool>(
  PlayfulMotionController.new,
);

class LiquidGlassConfigController extends Notifier<LiquidGlassConfig> {
  @override
  LiquidGlassConfig build() =>
      ref.watch(prefsStoreProvider).getLiquidGlassConfig();

  Future<void> update(LiquidGlassConfig config) async {
    if (state == config) return;
    state = config;
    await ref.read(prefsStoreProvider).setLiquidGlassConfig(config);
  }

  Future<void> setStyle(SongnestSurfaceStyle style) =>
      update(state.copyWith(style: style));

  Future<void> setClarity(LiquidGlassClarity clarity) =>
      update(state.copyWith(clarity: clarity));

  Future<void> setRefraction(double refraction) =>
      update(state.copyWith(refraction: refraction));

  Future<void> setGpuRefraction(bool enabled) =>
      update(state.copyWith(gpuRefraction: enabled));

  Future<void> setSlidingNavBar(bool enabled) =>
      update(state.copyWith(slidingNavBar: enabled));
}

final liquidGlassConfigProvider =
    NotifierProvider<LiquidGlassConfigController, LiquidGlassConfig>(
  LiquidGlassConfigController.new,
);

enum LibraryFilter {
  all('all'),
  playlists('playlists'),
  artists('artists'),
  downloaded('downloaded');

  const LibraryFilter(this.storageKey);
  final String storageKey;

  static LibraryFilter fromStorage(String raw) =>
      values.firstWhere((e) => e.storageKey == raw, orElse: () => all);
}

enum LibrarySort {
  recent('recent', 'Recents'),
  title('title', 'Alphabetical'),
  artist('artist', 'Artist');

  const LibrarySort(this.storageKey, this.label);
  final String storageKey;
  final String label;

  static LibrarySort fromStorage(String raw) =>
      values.firstWhere((e) => e.storageKey == raw, orElse: () => recent);
}

enum DownloadsGroupBy {
  songs('songs', 'Songs'),
  artists('artists', 'Artists'),
  albums('albums', 'Albums');

  const DownloadsGroupBy(this.storageKey, this.label);
  final String storageKey;
  final String label;

  static DownloadsGroupBy fromStorage(String raw) =>
      values.firstWhere((e) => e.storageKey == raw, orElse: () => songs);
}

@immutable
class LibraryViewState {
  const LibraryViewState({
    this.gridMode = false,
    this.sort = LibrarySort.recent,
    this.filter = LibraryFilter.all,
    this.downloadsGroup = DownloadsGroupBy.songs,
  });

  final bool gridMode;
  final LibrarySort sort;
  final LibraryFilter filter;
  final DownloadsGroupBy downloadsGroup;

  LibraryViewState copyWith({
    bool? gridMode,
    LibrarySort? sort,
    LibraryFilter? filter,
    DownloadsGroupBy? downloadsGroup,
  }) {
    return LibraryViewState(
      gridMode: gridMode ?? this.gridMode,
      sort: sort ?? this.sort,
      filter: filter ?? this.filter,
      downloadsGroup: downloadsGroup ?? this.downloadsGroup,
    );
  }
}

class LibraryViewController extends Notifier<LibraryViewState> {
  @override
  LibraryViewState build() {
    final prefs = ref.watch(prefsStoreProvider);
    return LibraryViewState(
      gridMode: prefs.getLibraryGridMode(),
      sort: LibrarySort.fromStorage(prefs.getLibrarySort()),
      filter: LibraryFilter.fromStorage(prefs.getLibraryFilter()),
      downloadsGroup: DownloadsGroupBy.fromStorage(prefs.getDownloadsGroup()),
    );
  }

  Future<void> setGridMode(bool gridMode) async {
    if (state.gridMode == gridMode) return;
    state = state.copyWith(gridMode: gridMode);
    await ref.read(prefsStoreProvider).setLibraryGridMode(gridMode);
  }

  Future<void> toggleGridMode() => setGridMode(!state.gridMode);

  Future<void> cycleSort() async {
    final next = switch (state.sort) {
      LibrarySort.recent => LibrarySort.title,
      LibrarySort.title => LibrarySort.artist,
      LibrarySort.artist => LibrarySort.recent,
    };
    state = state.copyWith(sort: next);
    await ref.read(prefsStoreProvider).setLibrarySort(next.storageKey);
  }

  Future<void> setSort(LibrarySort sort) async {
    if (state.sort == sort) return;
    state = state.copyWith(sort: sort);
    await ref.read(prefsStoreProvider).setLibrarySort(sort.storageKey);
  }

  Future<void> setFilter(LibraryFilter filter) async {
    if (state.filter == filter) return;
    state = state.copyWith(filter: filter);
    await ref.read(prefsStoreProvider).setLibraryFilter(filter.storageKey);
  }

  Future<void> setDownloadsGroup(DownloadsGroupBy group) async {
    if (state.downloadsGroup == group) return;
    state = state.copyWith(downloadsGroup: group);
    await ref.read(prefsStoreProvider).setDownloadsGroup(group.storageKey);
  }
}

final libraryViewProvider =
    NotifierProvider<LibraryViewController, LibraryViewState>(
  LibraryViewController.new,
);

class FollowedArtistsController extends Notifier<List<ArtistSummary>> {
  @override
  List<ArtistSummary> build() =>
      ref.watch(prefsStoreProvider).getFollowedArtists();

  bool isFollowing(ArtistSummary artist) => state.any(
        (a) =>
            (artist.id > 0 && a.id == artist.id) ||
            a.name.toLowerCase() == artist.name.toLowerCase(),
      );

  Future<void> toggleFollow(ArtistSummary artist) async {
    final already = isFollowing(artist);
    final next = already
        ? state
            .where(
              (a) =>
                  !((artist.id > 0 && a.id == artist.id) ||
                      a.name.toLowerCase() == artist.name.toLowerCase()),
            )
            .toList()
        : [artist, ...state];
    state = next;
    await ref.read(prefsStoreProvider).setFollowedArtists(next);
  }
}

final followedArtistsProvider =
    NotifierProvider<FollowedArtistsController, List<ArtistSummary>>(
  FollowedArtistsController.new,
);

class AutoplayRadioController extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsStoreProvider).getAutoplayRadio();

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(prefsStoreProvider).setAutoplayRadio(enabled);
  }
}

final autoplayRadioProvider = NotifierProvider<AutoplayRadioController, bool>(
  AutoplayRadioController.new,
);

final equalizerChannelProvider = Provider<AndroidEqualizerChannel>(
  (ref) => AndroidEqualizerChannel(),
);

final storageManagerProvider = Provider<StorageManager>(
  (ref) => StorageManager(),
);

class ActiveArtworkPaletteController extends Notifier<ArtworkPalette?> {
  int _gen = 0;

  @override
  ArtworkPalette? build() => null;

  Future<void> updateForCover(String? coverUrl) async {
    final gen = ++_gen;
    if (coverUrl == null || coverUrl.trim().isEmpty) {
      state = null;
      return;
    }
    try {
      final p = await ref
          .read(artworkColorExtractorProvider)
          .extractFromUrl(coverUrl);
      if (gen == _gen) {
        state = p == ArtworkPalette.fallback ? null : p;
      }
    } catch (_) {
      if (gen == _gen) state = null;
    }
  }
}

final activeArtworkPaletteProvider =
    NotifierProvider<ActiveArtworkPaletteController, ArtworkPalette?>(
  ActiveArtworkPaletteController.new,
);

class ServerBootState {
  const ServerBootState({
    this.health,
    this.checking = true,
    this.attempts = 0,
    this.lastError,
  });

  final HealthStatus? health;
  final bool checking;
  final int attempts;
  final String? lastError;

  bool get isOnline => health != null;

  ServerBootState copyWith({
    HealthStatus? health,
    bool clearHealth = false,
    bool? checking,
    int? attempts,
    String? lastError,
    bool clearError = false,
  }) {
    return ServerBootState(
      health: clearHealth ? null : (health ?? this.health),
      checking: checking ?? this.checking,
      attempts: attempts ?? this.attempts,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Checks backend readiness.
/// - In Standalone mode: opens local SQLite and reports online immediately
///   (no localhost socket probe, no false offline screen).
/// - In Custom Server mode: probes `/api/health` with exponential backoff and
///   human-friendly errors (never leaking ephemeral socket ports).
class ServerHealthController extends Notifier<ServerBootState> {
  Timer? _retryTimer;
  bool _disposed = false;
  int _generation = 0;

  @override
  ServerBootState build() {
    ref.onDispose(() {
      _disposed = true;
      _retryTimer?.cancel();
    });
    Future.microtask(boot);
    return const ServerBootState();
  }

  Future<void> boot({bool resetAttempts = true}) async {
    _retryTimer?.cancel();
    final gen = ++_generation;
    if (resetAttempts) {
      state = state.copyWith(checking: true, attempts: 0, clearError: true);
    }
    await _probe(gen, resetAttempts ? 0 : state.attempts);
  }

  Future<void> _probe(int gen, int attempt) async {
    if (_disposed || gen != _generation) return;
    final mode = ref.read(backendModeProvider);
    final customUrl = mode == BackendMode.customServer
        ? ref.read(prefsStoreProvider).getMusicServerUrl()
        : null;
    try {
      final health = await ref.read(musicApiProvider).fetchHealth();
      if (_disposed || gen != _generation) return;
      state = ServerBootState(
        health: health,
        checking: false,
        attempts: attempt,
      );
    } catch (e) {
      if (_disposed || gen != _generation) return;
      state = state.copyWith(
        clearHealth: true,
        checking: false,
        attempts: attempt,
        lastError: friendlyNetworkError(e, customServerUrl: customUrl),
      );
      if (mode == BackendMode.standalone || attempt >= 5) return;
      final delayMs = math.min(1000 * (1 << attempt), 8000);
      _retryTimer = Timer(
        Duration(milliseconds: delayMs),
        () => unawaited(_probe(gen, attempt + 1)),
      );
    }
  }
}

final serverHealthProvider =
    NotifierProvider<ServerHealthController, ServerBootState>(
  ServerHealthController.new,
);
