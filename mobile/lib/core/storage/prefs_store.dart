import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/account_models.dart';
import '../models/music_models.dart';

/// Build-time defaults (overridable via `--dart-define` or Settings).
const String kDefaultMusicServerUrl = String.fromEnvironment(
  'SONGNEST_API_URL',
  defaultValue: 'http://127.0.0.1:8787',
);

const String kDefaultAccountsUrl = String.fromEnvironment(
  'SONGNEST_ACCOUNTS_URL',
  defaultValue: 'https://api.songnest.smasduq.xyz',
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

class StoredSessionMeta {
  const StoredSessionMeta({
    required this.userId,
    required this.email,
    required this.accessExpiresAtMs,
  });

  final String userId;
  final String email;
  final int accessExpiresAtMs;

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'email': email,
        'accessExpiresAt': accessExpiresAtMs,
      };

  static StoredSessionMeta? tryFromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final userId = raw['userId'];
    final email = raw['email'];
    final exp = raw['accessExpiresAt'];
    if (userId is! String || email is! String || exp is! num) return null;
    return StoredSessionMeta(
      userId: userId,
      email: email,
      accessExpiresAtMs: exp.toInt(),
    );
  }
}

/// Persistent preferences store mirroring `localStorage` keys from `web/src`.
class PrefsStore {
  PrefsStore(this._prefs);

  final SharedPreferences _prefs;

  static const _themeKey = 'songnest-theme';
  static const _serverUrlKey = 'songnest-server-url';
  static const _accountsUrlKey = 'songnest-accounts-url';
  static const _downloadedDzKey = 'songnest-downloaded-dz';
  static const _sessionMetaKey = 'songnest-accounts-session';
  static const _lastPlaybackKey = 'songnest-last-playback';
  static const _volumeKey = 'songnest-volume';
  static const _mutedKey = 'songnest-muted-v2';

  static String _outboxKey(String userId) => 'songnest-sync-outbox:$userId';
  static String _cursorKey(String userId) => 'songnest-sync-cursor:$userId';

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

  // --- Server URLs ---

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

  String getAccountsUrl() {
    final raw = _prefs.getString(_accountsUrlKey);
    if (raw == null || raw.trim().isEmpty) {
      return _stripTrailingSlashes(kDefaultAccountsUrl);
    }
    return _stripTrailingSlashes(raw.trim());
  }

  bool hasCustomAccountsUrl() =>
      (_prefs.getString(_accountsUrlKey)?.trim().isNotEmpty ?? false);

  Future<void> setAccountsUrl(String url) async {
    final cleaned = _stripTrailingSlashes(url.trim());
    if (cleaned.isEmpty) {
      await _prefs.remove(_accountsUrlKey);
    } else {
      await _prefs.setString(_accountsUrlKey, cleaned);
    }
  }

  Future<void> resetAccountsUrl() => _prefs.remove(_accountsUrlKey);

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

  // --- Session metadata (tokens live in SecureTokenStore) ---

  StoredSessionMeta? getSessionMeta() {
    final raw = _prefs.getString(_sessionMetaKey);
    if (raw == null) return null;
    try {
      return StoredSessionMeta.tryFromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> setSessionMeta(StoredSessionMeta meta) async {
    await _prefs.setString(_sessionMetaKey, jsonEncode(meta.toJson()));
  }

  Future<void> updateStoredEmail(String email) async {
    final current = getSessionMeta();
    if (current == null) return;
    await setSessionMeta(
      StoredSessionMeta(
        userId: current.userId,
        email: email,
        accessExpiresAtMs: current.accessExpiresAtMs,
      ),
    );
  }

  Future<void> clearSessionMeta() => _prefs.remove(_sessionMetaKey);

  // --- Likes Sync Outbox & Cursor ---

  List<LikeChange> loadOutbox(String userId) {
    final raw = _prefs.getString(_outboxKey(userId));
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(LikeChange.fromJson)
            .toList();
      }
    } catch (_) {
      // Corrupt outbox; treat as empty.
    }
    return const [];
  }

  /// Queue a change, collapsing older entries for the same track.
  Future<void> enqueueChange(String userId, LikeChange change) async {
    final rest = loadOutbox(userId)
        .where((c) => c.trackId != change.trackId)
        .toList()
      ..add(change);
    await _prefs.setString(
      _outboxKey(userId),
      jsonEncode(rest.map((c) => c.toJson()).toList()),
    );
  }

  Future<void> dropPushed(String userId, int count) async {
    final current = loadOutbox(userId);
    final rest = count >= current.length ? <LikeChange>[] : current.sublist(count);
    await _prefs.setString(
      _outboxKey(userId),
      jsonEncode(rest.map((c) => c.toJson()).toList()),
    );
  }

  int getSyncCursor(String userId) => _prefs.getInt(_cursorKey(userId)) ?? 0;

  Future<void> setSyncCursor(String userId, int cursor) =>
      _prefs.setInt(_cursorKey(userId), cursor);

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

  static String _stripTrailingSlashes(String url) =>
      url.replaceAll(RegExp(r'/+$'), '');
}
