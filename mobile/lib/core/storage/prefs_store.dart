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
  });

  final String trackId;
  final double positionSeconds;
  final Song song;

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'position': positionSeconds,
        'song': song.toJson(includeStreamUrl: false),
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
  static const _homeWidgetConfigKey = 'songnest-home-widget-config-v1';

  // --- Theme ---

  ThemeMode getThemeMode() {
    final raw = _prefs.getString(_themeKey);
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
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

  static String _stripTrailingSlashes(String url) =>
      url.replaceAll(RegExp(r'/+$'), '');
}
