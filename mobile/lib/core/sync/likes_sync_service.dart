import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_provider.dart';
import '../../app/providers.dart';

class SyncStatus {
  const SyncStatus({
    this.syncing = false,
    this.lastSyncAt,
    this.lastError,
  });

  final bool syncing;
  final DateTime? lastSyncAt;
  final String? lastError;

  SyncStatus copyWith({
    bool? syncing,
    DateTime? lastSyncAt,
    bool clearLastSyncAt = false,
    String? lastError,
    bool clearError = false,
  }) {
    return SyncStatus(
      syncing: syncing ?? this.syncing,
      lastSyncAt: clearLastSyncAt ? null : (lastSyncAt ?? this.lastSyncAt),
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class LikesSyncController extends Notifier<SyncStatus> {
  Timer? _periodicTimer;
  bool _disposed = false;

  @override
  SyncStatus build() {
    ref.onDispose(() {
      _disposed = true;
      _periodicTimer?.cancel();
    });

    // Start periodic sync when authenticated.
    ref.listen<AsyncValue<AuthState>>(authProvider, (prev, next) {
      final wasAuth = prev?.value is AuthAuthenticated;
      final isAuth = next.value is AuthAuthenticated;
      if (isAuth && !wasAuth) {
        _startPeriodicSync();
        unawaited(syncNow());
      } else if (!isAuth && wasAuth) {
        _periodicTimer?.cancel();
      }
    });

    // Kick off sync if already authenticated.
    final auth = ref.read(authProvider).value;
    if (auth is AuthAuthenticated) {
      _startPeriodicSync();
      Future.microtask(() => syncNow());
    }

    return const SyncStatus();
  }

  void _startPeriodicSync() {
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => unawaited(syncNow()),
    );
  }

  Future<void> syncNow() async {
    if (_disposed || state.syncing) return;
    final auth = ref.read(authProvider).value;
    if (auth is! AuthAuthenticated) return;

    state = state.copyWith(syncing: true, clearError: true);
    try {
      await _pushLocal();
      await _pullRemote();
      if (_disposed) return;
      state = state.copyWith(
        syncing: false,
        lastSyncAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(syncing: false, lastError: e.toString());
    }
  }

  Future<void> _pushLocal() async {
    final tokenStore = ref.read(tokenStoreProvider);
    final accessToken = await tokenStore.getAccessToken();
    if (accessToken == null) return;

    final db = ref.read(localDbProvider);
    final unsyncedRows = await db.getUnsyncedLikes();
    if (unsyncedRows.isEmpty) return;

    final changes = unsyncedRows.map((row) {
      final likedAtEpoch = (row['liked_at'] as num?)?.toInt() ?? 0;
      final syncedAtEpoch = (row['synced_at'] as num?)?.toInt();
      final isDelete = syncedAtEpoch == -1;
      return <String, dynamic>{
        'track_id': row['key'] as String? ?? '',
        'liked': !isDelete,
        'updated_at': DateTime.fromMillisecondsSinceEpoch(
          likedAtEpoch * 1000,
          isUtc: true,
        ).toIso8601String(),
        'title': row['title'] as String? ?? '',
        'artist': row['artist'] as String? ?? '',
        'album': row['album'] as String? ?? '',
        'cover': row['cover'] as String? ?? '',
        'duration': (row['duration'] as num?)?.toInt() ?? 0,
      };
    }).toList();

    final api = ref.read(accountsApiProvider);
    final res = await api.pushLikes(accessToken, changes);

    final prefs = ref.read(prefsStoreProvider);
    await prefs.setSyncLikesCursor(res.cursor);

    // Mark pushed rows as synced.
    for (final row in unsyncedRows) {
      final key = row['key'] as String? ?? '';
      if (key.isNotEmpty) {
        await db.markLikeSynced(key);
      }
    }
  }

  Future<void> _pullRemote() async {
    final tokenStore = ref.read(tokenStoreProvider);
    final accessToken = await tokenStore.getAccessToken();
    if (accessToken == null) return;

    final prefs = ref.read(prefsStoreProvider);
    final db = ref.read(localDbProvider);
    final api = ref.read(accountsApiProvider);

    var cursor = prefs.getSyncLikesCursor();
    while (true) {
      final res = await api.pullLikes(accessToken, since: cursor);
      if (res.changes.isEmpty) {
        await prefs.setSyncLikesCursor(res.cursor);
        break;
      }

      for (final change in res.changes) {
        await db.upsertLikeFromSync(
          key: change.trackId,
          title: change.title,
          artist: change.artist,
          album: change.album,
          cover: change.cover,
          liked: change.liked,
          updatedAt: change.updatedAt,
          duration: change.duration,
        );
      }

      cursor = res.cursor;
      await prefs.setSyncLikesCursor(cursor);

      if (res.changes.length < 500) break;
    }
  }
}

final likesSyncProvider = NotifierProvider<LikesSyncController, SyncStatus>(
  LikesSyncController.new,
);
