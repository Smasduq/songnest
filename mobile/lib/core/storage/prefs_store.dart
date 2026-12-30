import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../theme/songnest_theme.dart';
import '../../features/widgets/widget_models.dart';

/// Build-time default music server URL (overridable via `--dart-define` or Settings).
const String kDefaultMusicServerUrl = String.fromEnvironment(
  'SONGNEST_API_URL',
  defaultValue: 'http://127.0.0.1:8787',
);

class SavedPlayback {
  const SavedPlayback({
    required this.trackId,
    required this.positionSeconds,
    required this.song,
    this.wasPlaying = false,
  });

  final String trackId;
  final double positionSeconds;
  final Song song;
  final bool wasPlaying;

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'position': positionSeconds,
        'song': song.toJson(includeStreamUrl: false),
        'wasPlaying': wasPlaying,
      };

  static SavedPlayback? tryFromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final trackId = raw['trackId'];
    final pos = raw['position'];
    final songMap = raw['song'];
    if (trackId is! String || pos is! num || !pos.isFinite || pos < 0) {
      return null;
    }
    if (songMap is! Map<String, dynamic>) return null;
    final song = Song.fromJson(songMap);
    if (song.id != trackId) return null;
    return SavedPlayback(
      trackId: trackId,
      positionSeconds: pos.toDouble(),
      song: song,
      wasPlaying: raw['wasPlaying'] == true,
    );
  }
}

/// How the Android app fetches catalog/streams/downloads.
/// - `standalone`: 100% on-device Dart engine (Deezer + YouTube + LRCLIB + SQLite)
/// - `customServer`: talks to an external `songnest serve` server over HTTP/LAN
enum BackendMode { standalone, customServer }

/// Persistent preferences store mirroring local `localStorage` keys from `web/src`.
class PrefsStore {
  PrefsStore(this._prefs);

  final SharedPreferences _prefs;

  static const _themeKey = 'songnest-theme';
  static const _amoledModeKey = 'songnest-amoled-mode';
  static const _paletteKey = 'songnest-palette';
  static const _fontKey = 'songnest-font';
  static const _hideLyricsSyncKey = 'songnest-hide-lyrics-sync';
  static const _lyricsSparklesKey = 'songnest-lyrics-sparkles';
  static const _lyricsGlassBgKey = 'songnest-lyrics-glass-bg';
  static const _onboardingDoneKey = 'songnest-onboarding-done-v1';
  static const _userProfileKey = 'songnest-user-profile-v1';
  static const _dynamicArtworkKey = 'songnest-dynamic-artwork';
  static const _playfulMotionKey = 'songnest-playful-motion';
  static const _autoplayRadioKey = 'songnest-autoplay-radio';
  static const _searchHistoryKey = 'songnest-search-history';
  static const _backendModeKey = 'songnest-backend-mode';
  static const _serverUrlKey = 'songnest-server-url';
  static const _downloadedDzKey = 'songnest-downloaded-dz';
  static const _lastPlaybackKey = 'songnest-last-playback';
  static const _volumeKey = 'songnest-volume';
  static const _mutedKey = 'songnest-muted-v2';
  static const _updateCacheKey = 'songnest-update-check-v1';
  static const _dismissedUpdateTagKey = 'songnest-dismissed-update-tag-v1';
  static const _homeWidgetConfigKey = 'songnest-home-widget-config-v1';
  static const _liquidGlassConfigKey = 'songnest-liquid-glass-v1';
  static const _libraryGridModeKey = 'songnest-library-grid-v1';
  static const _librarySortKey = 'songnest-library-sort-v1';
  static const _libraryFilterKey = 'songnest-library-filter-v1';
  static const _downloadsGroupKey = 'songnest-downloads-group-v1';
  static const _followedArtistsKey = 'songnest-followed-artists-v1';
  static const _syncLikesCursorKey = 'songnest-sync-likes-cursor-v1';

  // --- Theme ---

  ThemeMode getThemeMode() {
    final raw = _prefs.getString(_themeKey);
    return switch (raw) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.dark,
    };
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs.setString(_themeKey, value);
  }

  bool getAmoledMode() => _prefs.getBool(_amoledModeKey) ?? false;

  Future<void> setAmoledMode(bool enabled) =>
      _prefs.setBool(_amoledModeKey, enabled);

  SongnestPalette getPalette() =>
      SongnestPalette.fromStorage(_prefs.getString(_paletteKey));

  Future<void> setPalette(SongnestPalette palette) =>
      _prefs.setString(_paletteKey, palette.storageKey);

  SongnestFont getFont() =>
      SongnestFont.fromStorage(_prefs.getString(_fontKey));

  Future<void> setFont(SongnestFont font) =>
      _prefs.setString(_fontKey, font.storageKey);

  bool getHideLyricsSyncControls() =>
      _prefs.getBool(_hideLyricsSyncKey) ?? false;

  Future<void> setHideLyricsSyncControls(bool hide) =>
      _prefs.setBool(_hideLyricsSyncKey, hide);

  bool getLyricsSparkles() => _prefs.getBool(_lyricsSparklesKey) ?? true;

  Future<void> setLyricsSparkles(bool enabled) =>
      _prefs.setBool(_lyricsSparklesKey, enabled);

  bool getLyricsGlassBackground() => _prefs.getBool(_lyricsGlassBgKey) ?? true;

  Future<void> setLyricsGlassBackground(bool enabled) =>
      _prefs.setBool(_lyricsGlassBgKey, enabled);

  bool getOnboardingCompleted() =>
      _prefs.getBool(_onboardingDoneKey) ?? false;

  Future<void> setOnboardingCompleted(bool completed) =>
      _prefs.setBool(_onboardingDoneKey, completed);

  Map<String, dynamic> getUserProfileMap() {
    final raw = _prefs.getString(_userProfileKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Fall back to empty profile.
    }
    return const {};
  }

  Future<void> setUserProfileMap(Map<String, dynamic> data) =>
      _prefs.setString(_userProfileKey, jsonEncode(data));

  bool getDynamicArtworkAccent() => _prefs.getBool(_dynamicArtworkKey) ?? true;

  Future<void> setDynamicArtworkAccent(bool enabled) =>
      _prefs.setBool(_dynamicArtworkKey, enabled);

  bool getPlayfulMotion() => _prefs.getBool(_playfulMotionKey) ?? true;

  Future<void> setPlayfulMotion(bool enabled) =>
      _prefs.setBool(_playfulMotionKey, enabled);

  bool getAutoplayRadio() => _prefs.getBool(_autoplayRadioKey) ?? true;

  Future<void> setAutoplayRadio(bool enabled) =>
      _prefs.setBool(_autoplayRadioKey, enabled);

  List<String> getSearchHistory() =>
      _prefs.getStringList(_searchHistoryKey) ?? const [];

  Future<void> addSearchHistory(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    final next = [
      clean,
      ...getSearchHistory()
          .where((q) => q.toLowerCase() != clean.toLowerCase()),
    ].take(10).toList();
    await _prefs.setStringList(_searchHistoryKey, next);
  }

  Future<void> removeSearchHistory(String query) async {
    final next = getSearchHistory().where((q) => q != query).toList();
    await _prefs.setStringList(_searchHistoryKey, next);
  }

  Future<void> clearSearchHistory() => _prefs.remove(_searchHistoryKey);

  // --- Backend Mode & Music Server URL ---

  BackendMode getBackendMode() {
    final raw = _prefs.getString(_backendModeKey);
    return raw == 'customServer'
        ? BackendMode.customServer
        : BackendMode.standalone;
  }

  Future<void> setBackendMode(BackendMode mode) async {
    await _prefs.setString(
      _backendModeKey,
      mode == BackendMode.customServer ? 'customServer' : 'standalone',
    );
  }

  String getMusicServerUrl() {
    final raw = _prefs.getString(_serverUrlKey);
    if (raw == null || raw.trim().isEmpty) {
      return _stripTrailingSlashes(kDefaultMusicServerUrl);
    }
    return _stripTrailingSlashes(raw.trim());
  }

  Future<void> setMusicServerUrl(String url) async {
    final cleaned = _stripTrailingSlashes(url.trim());
    if (cleaned.isEmpty) {
      await _prefs.remove(_serverUrlKey);
    } else {
      await _prefs.setString(_serverUrlKey, cleaned);
    }
  }

  Future<void> resetMusicServerUrl() => _prefs.remove(_serverUrlKey);

  // --- Downloaded Deezer IDs ---

  Set<int> getDownloadedDz() {
    final raw = _prefs.getString(_downloadedDzKey);
    if (raw == null) return <int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<num>().map((n) => n.toInt()).toSet();
      }
    } catch (_) {
      // Corrupt entry; start clean.
    }
    return <int>{};
  }

  Future<void> setDownloadedDz(Set<int> ids) async {
    await _prefs.setString(_downloadedDzKey, jsonEncode(ids.toList()));
  }

  // --- Playback Persistence ---

  SavedPlayback? getLastPlayback() {
    final raw = _prefs.getString(_lastPlaybackKey);
    if (raw == null) return null;
    try {
      return SavedPlayback.tryFromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> setLastPlayback(SavedPlayback saved) async {
    await _prefs.setString(_lastPlaybackKey, jsonEncode(saved.toJson()));
  }

  double getVolume() => (_prefs.getDouble(_volumeKey) ?? 1.0).clamp(0.0, 1.0);

  Future<void> setVolume(double v) =>
      _prefs.setDouble(_volumeKey, v.clamp(0.0, 1.0));

  bool getMuted() => _prefs.getBool(_mutedKey) ?? false;

  Future<void> setMuted(bool muted) => _prefs.setBool(_mutedKey, muted);

  // --- Update check cache ---

  String? getUpdateCacheJson() => _prefs.getString(_updateCacheKey);

  Future<void> setUpdateCacheJson(String raw) =>
      _prefs.setString(_updateCacheKey, raw);

  String? getDismissedUpdateTag() => _prefs.getString(_dismissedUpdateTagKey);

  Future<void> setDismissedUpdateTag(String? tag) async {
    if (tag == null || tag.trim().isEmpty) {
      await _prefs.remove(_dismissedUpdateTagKey);
    } else {
      await _prefs.setString(_dismissedUpdateTagKey, tag.trim());
    }
  }

  // --- Home Screen Widget Customization ---

  HomeWidgetConfig getHomeWidgetConfig() {
    final raw = _prefs.getString(_homeWidgetConfigKey);
    if (raw == null || raw.isEmpty) return HomeWidgetConfig.defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return HomeWidgetConfig.fromJson(decoded);
      }
    } catch (_) {
      // Corrupt config; fall back to defaults.
    }
    return HomeWidgetConfig.defaults;
  }

  Future<void> setHomeWidgetConfig(HomeWidgetConfig config) =>
      _prefs.setString(_homeWidgetConfigKey, jsonEncode(config.toJson()));

  // --- Liquid Glass UI Customization ---

  LiquidGlassConfig getLiquidGlassConfig() {
    final raw = _prefs.getString(_liquidGlassConfigKey);
    if (raw == null || raw.isEmpty) return LiquidGlassConfig.defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return LiquidGlassConfig.fromJson(decoded);
      }
    } catch (_) {
      // Corrupt config; fall back to defaults.
    }
    return LiquidGlassConfig.defaults;
  }

  Future<void> setLiquidGlassConfig(LiquidGlassConfig config) =>
      _prefs.setString(_liquidGlassConfigKey, jsonEncode(config.toJson()));

  // --- Library View & Organization Preferences ---

  bool getLibraryGridMode() => _prefs.getBool(_libraryGridModeKey) ?? false;

  Future<void> setLibraryGridMode(bool gridMode) =>
      _prefs.setBool(_libraryGridModeKey, gridMode);

  String getLibrarySort() => _prefs.getString(_librarySortKey) ?? 'recent';

  Future<void> setLibrarySort(String sort) =>
      _prefs.setString(_librarySortKey, sort);

  String getLibraryFilter() => _prefs.getString(_libraryFilterKey) ?? 'all';

  Future<void> setLibraryFilter(String filter) =>
      _prefs.setString(_libraryFilterKey, filter);

  String getDownloadsGroup() => _prefs.getString(_downloadsGroupKey) ?? 'songs';

  Future<void> setDownloadsGroup(String group) =>
      _prefs.setString(_downloadsGroupKey, group);

  // --- Followed Artists ---

  List<ArtistSummary> getFollowedArtists() {
    final raw = _prefs.getString(_followedArtistsKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(ArtistSummary.fromJson)
            .where((a) => a.name.trim().isNotEmpty)
            .toList();
      }
    } catch (_) {
      // Corrupt entry; start clean.
    }
    return const [];
  }

  Future<void> setFollowedArtists(List<ArtistSummary> artists) =>
      _prefs.setString(
        _followedArtistsKey,
        jsonEncode(artists.map((a) => a.toJson()).toList()),
      );

  // --- Cloud Sync Cursor ---

  int getSyncLikesCursor() => _prefs.getInt(_syncLikesCursorKey) ?? 0;

  Future<void> setSyncLikesCursor(int cursor) =>
      _prefs.setInt(_syncLikesCursorKey, cursor);

  Future<void> clearSyncLikesCursor() => _prefs.remove(_syncLikesCursorKey);

  static String _stripTrailingSlashes(String url) =>
      url.replaceAll(RegExp(r'/+$'), '');
}
