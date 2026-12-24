import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/artwork/artwork_color_extractor.dart';
import '../../core/native/android_widget_channel.dart';
import '../../core/theme/songnest_theme.dart';
import '../library/music_data_controller.dart';
import '../player/player_controller.dart';
import 'widget_models.dart';

final androidWidgetChannelProvider = Provider<AndroidWidgetChannel>(
  (ref) => AndroidWidgetChannel(),
);

class HomeWidgetConfigController extends Notifier<HomeWidgetConfig> {
  @override
  HomeWidgetConfig build() =>
      ref.watch(prefsStoreProvider).getHomeWidgetConfig();

  Future<void> _update(HomeWidgetConfig next) async {
    if (next == state) return;
    state = next;
    await ref.read(prefsStoreProvider).setHomeWidgetConfig(next);
  }

  Future<void> setSelectedStyle(HomeWidgetStyle style) =>
      _update(state.copyWith(selectedStyle: style));

  Future<void> setTheme(HomeWidgetTheme theme) =>
      _update(state.copyWith(theme: theme));

  Future<void> setCornerStyle(HomeWidgetCornerStyle cornerStyle) =>
      _update(state.copyWith(cornerStyle: cornerStyle));

  Future<void> setAccentPreset(HomeWidgetAccentPreset preset) =>
      _update(state.copyWith(accentPreset: preset));

  Future<void> setFontStyle(HomeWidgetFontStyle fontStyle) =>
      _update(state.copyWith(fontStyle: fontStyle));

  Future<void> setProgressStyle(HomeWidgetProgressStyle progressStyle) =>
      _update(state.copyWith(progressStyle: progressStyle));

  Future<void> setOpacity(double opacity) =>
      _update(state.copyWith(opacity: opacity));

  Future<void> setShowArtwork(bool value) =>
      _update(state.copyWith(showArtwork: value));

  Future<void> setShowArtist(bool value) =>
      _update(state.copyWith(showArtist: value));

  Future<void> setShowProgress(bool value) =>
      _update(state.copyWith(showProgress: value));

  Future<void> setShowLikeButton(bool value) =>
      _update(state.copyWith(showLikeButton: value));

  Future<void> setShowUpNext(bool value) =>
      _update(state.copyWith(showUpNext: value));

  Future<void> setShowTimestamps(bool value) =>
      _update(state.copyWith(showTimestamps: value));

  Future<void> resetDefaults() => _update(HomeWidgetConfig.defaults);
}

final homeWidgetConfigProvider =
    NotifierProvider<HomeWidgetConfigController, HomeWidgetConfig>(
  HomeWidgetConfigController.new,
);

/// Builds a [HomeWidgetPlaybackSnapshot] from live player, artwork palette,
/// app theme palette, and likes state.
HomeWidgetPlaybackSnapshot buildWidgetPlaybackSnapshot({
  required PlayerState player,
  required PlaybackTime time,
  required MusicDataState musicData,
  required ArtworkPalette? artPalette,
  required SongnestPalette appPalette,
}) {
  final track = player.currentTrack;
  final primary = artPalette?.first ?? appPalette.swatchPrimary;
  final secondary = artPalette?.second ?? appPalette.swatchAccent;

  if (track == null) {
    return HomeWidgetPlaybackSnapshot(
      hasTrack: false,
      title: 'Songnest',
      artist: 'Tap to play music',
      playing: false,
      liked: false,
      primaryColorArgb: primary.toARGB32(),
      secondaryColorArgb: secondary.toARGB32(),
    );
  }

  final durMs = time.duration.inMilliseconds > 0
      ? time.duration.inMilliseconds
      : track.duration * 1000;

  final upNextCovers = <String>[];
  if (player.queue.isNotEmpty) {
    final startIdx = (player.index + 1).clamp(0, player.queue.length);
    for (var i = startIdx; i < player.queue.length && upNextCovers.length < 3; i++) {
      final url = player.queue[i].coverUrl.trim();
      if (url.isNotEmpty) upNextCovers.add(url);
    }
  }

  return HomeWidgetPlaybackSnapshot(
    hasTrack: true,
    title: track.title,
    artist: track.artist,
    album: track.album,
    coverUrl: track.coverUrl,
    upNextCovers: upNextCovers,
    playing: player.playing,
    liked: musicData.isLiked(track),
    positionMs: time.position.inMilliseconds,
    durationMs: durMs,
    primaryColorArgb: primary.toARGB32(),
    secondaryColorArgb: secondary.toARGB32(),
  );
}

/// Manages bidirectional sync between Flutter state and Android AppWidgets.
/// Watched once near the app root ([SongnestApp]) so home screen widgets stay
/// live whenever playback, likes, artwork colors, or widget styles change.
class HomeWidgetSyncCoordinator {
  HomeWidgetSyncCoordinator(this._ref) {
    _actionSub = _ref.read(androidWidgetChannelProvider).actionStream.listen(
      _handleWidgetAction,
    );
  }

  final Ref _ref;
  StreamSubscription<String>? _actionSub;
  DateTime _lastProgressSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;

  void syncNow() {
    if (_disposed) return;
    final config = _ref.read(homeWidgetConfigProvider);
    final snapshot = buildWidgetPlaybackSnapshot(
      player: _ref.read(playerProvider),
      time: _ref.read(playbackTimeProvider),
      musicData: _ref.read(musicDataProvider),
      artPalette: _ref.read(activeArtworkPaletteProvider),
      appPalette: _ref.read(themePaletteProvider),
    );
    _lastProgressSyncAt = DateTime.now();
    unawaited(
      _ref.read(androidWidgetChannelProvider).syncState(
            config: config,
            snapshot: snapshot,
          ),
    );
  }

  void syncProgressThrottled() {
    if (_disposed) return;
    final now = DateTime.now();
    if (now.difference(_lastProgressSyncAt) < const Duration(seconds: 5)) {
      return;
    }
    syncNow();
  }

  void _handleWidgetAction(String action) {
    if (_disposed) return;
    final playerCtrl = _ref.read(playerProvider.notifier);
    switch (action) {
      case 'play_pause':
        playerCtrl.toggle();
      case 'next':
        playerCtrl.next(manual: true);
      case 'previous':
        playerCtrl.prev();
      case 'toggle_like':
        final track = _ref.read(playerProvider).currentTrack;
        if (track != null) {
          unawaited(_ref.read(musicDataProvider.notifier).toggleLike(track));
        }
    }
  }

  void dispose() {
    _disposed = true;
    unawaited(_actionSub?.cancel());
  }
}

final homeWidgetSyncProvider = Provider<HomeWidgetSyncCoordinator>((ref) {
  final coordinator = HomeWidgetSyncCoordinator(ref);
  ref.onDispose(coordinator.dispose);

  ref.listen(homeWidgetConfigProvider, (_, _) => coordinator.syncNow());
  ref.listen(
    playerProvider.select((s) => (s.currentTrack?.id, s.playing)),
    (_, _) => coordinator.syncNow(),
  );
  ref.listen(
    musicDataProvider.select((s) => s.likes),
    (_, _) => coordinator.syncNow(),
  );
  ref.listen(activeArtworkPaletteProvider, (_, _) => coordinator.syncNow());
  ref.listen(themePaletteProvider, (_, _) => coordinator.syncNow());
  ref.listen(playbackTimeProvider, (_, _) => coordinator.syncProgressThrottled());

  Future.microtask(coordinator.syncNow);
  return coordinator;
});
