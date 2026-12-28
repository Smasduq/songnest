import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/api/music_api_client.dart';
import '../../core/api/music_backend.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/sync/likes_sync_service.dart';
import 'download_queue_controller.dart';

class MusicDataState {
  const MusicDataState({
    this.library = const [],
    this.suggestions = const [],
    this.likes = const {},
    this.likedRows = const [],
    this.downloadedDz = const {},
    this.pendingDeleteIds = const {},
    this.loading = true,
    this.loadError,
    this.suggestionsError,
    this.downloaderStatus,
  });

  final List<Song> library;
  final List<SearchHit> suggestions;
  final Set<String> likes;
  final List<LikedRow> likedRows;
  final Set<int> downloadedDz;
  final Set<String> pendingDeleteIds;
  final bool loading;
  final String? loadError;
  final String? suggestionsError;
  final DownloaderStatus? downloaderStatus;

  List<Song> get visibleLibrary =>
      library.where((t) => !pendingDeleteIds.contains(t.id)).toList();

  Set<int> get libraryDz => library
      .map((t) => t.deezerId)
      .whereType<int>()
      .where((id) => id != 0)
      .toSet();

  List<Song> get likedSongs =>
      likedRows.map((r) => r.toSong(library: library)).toList();

  /// True when the song exists on disk (mirrors `isDownloaded` in `App.tsx`).
  bool isDownloaded(Song song) {
    if (song.id.startsWith('db-')) return true;
    final dz = song.deezerId ?? dzOf(song);
    if (dz == null) return false;
    return libraryDz.contains(dz) || downloadedDz.contains(dz);
  }

  bool isLiked(Song song) {
    final key = likeKeyFor(song);
    return key != null && likes.contains(key);
  }

  MusicDataState copyWith({
    List<Song>? library,
    List<SearchHit>? suggestions,
    Set<String>? likes,
    List<LikedRow>? likedRows,
    Set<int>? downloadedDz,
    Set<String>? pendingDeleteIds,
    bool? loading,
    String? loadError,
    bool clearLoadError = false,
    String? suggestionsError,
    bool clearSuggestionsError = false,
    DownloaderStatus? downloaderStatus,
    bool clearDownloaderStatus = false,
  }) {
    return MusicDataState(
      library: library ?? this.library,
      suggestions: suggestions ?? this.suggestions,
      likes: likes ?? this.likes,
      likedRows: likedRows ?? this.likedRows,
      downloadedDz: downloadedDz ?? this.downloadedDz,
      pendingDeleteIds: pendingDeleteIds ?? this.pendingDeleteIds,
      loading: loading ?? this.loading,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      suggestionsError: clearSuggestionsError
          ? null
          : (suggestionsError ?? this.suggestionsError),
      downloaderStatus: clearDownloaderStatus
          ? null
          : (downloaderStatus ?? this.downloaderStatus),
    );
  }
}

/// Optional callback invoked when a library song is removed so the player
/// can unqueue / skip if it was playing.
final onTrackRemovedProvider =
    Provider<void Function(String songId)?>((ref) => null);

/// Central state for library, suggestions, likes, downloadedDz persistence,
/// 6-second Undo delete, and 60s downloader health banner polling.
class MusicDataController extends Notifier<MusicDataState> {
  final Map<String, Timer> _deleteTimers = {};
  Timer? _downloaderPollTimer;
  bool _disposed = false;

  /// Overridable for fast unit tests.
  Duration deleteUndoDuration = kDeleteUndoDuration;

  @override
  MusicDataState build() {
    final prefs = ref.read(prefsStoreProvider);
    ref.onDispose(() {
      _disposed = true;
      _downloaderPollTimer?.cancel();
      for (final t in _deleteTimers.values) {
        t.cancel();
      }
      _deleteTimers.clear();
    });

    // React whenever the server transitions from offline -> online.
    ref.listen<ServerBootState>(serverHealthProvider, (prev, next) {
      if (next.isOnline && !(prev?.isOnline ?? false)) {
        unawaited(loadAll());
      }
    });

    // Reload whenever the user switches between On-Device and Custom Server.
    ref.listen<BackendMode>(backendModeProvider, (prev, next) {
      if (prev != null && prev != next) {
        state = state.copyWith(
          loading: true,
          clearLoadError: true,
          clearSuggestionsError: true,
        );
        unawaited(loadAll());
      }
    });

    Future.microtask(() async {
      await loadAll();
      _startDownloaderPoll();
    });

    return MusicDataState(downloadedDz: prefs.getDownloadedDz());
  }

  void _startDownloaderPoll() {
    _downloaderPollTimer?.cancel();
    _downloaderPollTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(refreshDownloaderStatus()),
    );
  }

  Future<void> loadAll() async {
    await Future.wait([
      refreshLibrary(),
      refreshSuggestions(),
      refreshLikes(),
      refreshDownloaderStatus(),
    ]);
    if (_disposed) return;
    state = state.copyWith(loading: false);

    // Self-heal single-artist rows to full contributor credits (mirrors App.tsx).
    try {
      final res = await ref.read(musicApiProvider).refreshArtists();
      if (_disposed) return;
      if (res.tracksUpdated > 0) await refreshLibrary();
      if (res.likesUpdated > 0) await refreshLikes();
    } catch (_) {
      // Best-effort self-heal.
    }
  }

  Future<void> refreshLibrary() async {
    try {
      final tracks = await ref.read(musicApiProvider).fetchLibrary();
      if (_disposed) return;

      // Bidirectional reconciliation of persisted downloadedDz against disk.
      final onDisk = tracks
          .map((t) => t.deezerId)
          .whereType<int>()
          .where((id) => id != 0)
          .toSet();
      final reconciled = {
        ...state.downloadedDz.where(onDisk.contains),
        ...onDisk,
      };
      if (!_setsEqual(reconciled, state.downloadedDz)) {
        await ref.read(prefsStoreProvider).setDownloadedDz(reconciled);
      }
      if (_disposed) return;
      state = state.copyWith(
        library: tracks,
        downloadedDz: reconciled,
        clearLoadError: true,
        loading: false,
      );
    } catch (e) {
      if (_disposed) return;
      final customUrl = ref.read(backendModeProvider) == BackendMode.customServer
          ? ref.read(prefsStoreProvider).getMusicServerUrl()
          : null;
      state = state.copyWith(
        loadError: friendlyNetworkError(e, customServerUrl: customUrl),
        loading: false,
      );
    }
  }

  Future<void> refreshSuggestions() async {
    try {
      final next = await ref.read(musicApiProvider).fetchSuggestions();
      if (_disposed) return;
      state = state.copyWith(
        suggestions: next,
        clearSuggestionsError: true,
      );
    } catch (e) {
      if (_disposed) return;
      final customUrl = ref.read(backendModeProvider) == BackendMode.customServer
          ? ref.read(prefsStoreProvider).getMusicServerUrl()
          : null;
      state = state.copyWith(
        suggestions: const [],
        suggestionsError: friendlyNetworkError(e, customServerUrl: customUrl),
      );
    }
  }

  Future<void> refreshLikes() async {
    try {
      final rows = await ref.read(musicApiProvider).fetchLikedRows();
      if (_disposed) return;
      state = state.copyWith(
        likedRows: rows,
        likes: rows.map((r) => r.key).toSet(),
      );
    } catch (_) {
      // Keep previous optimistic state when offline.
    }
  }

  Future<void> refreshDownloaderStatus() async {
    try {
      final status = await ref.read(musicApiProvider).fetchDownloader();
      if (_disposed) return;
      state = state.copyWith(downloaderStatus: status);
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(clearDownloaderStatus: true);
    }
  }

  Future<void> updateDownloaderInline() async {
    final toast = ref.read(toastProvider.notifier);
    try {
      final s = await ref.read(musicApiProvider).postDownloaderUpdate();
      if (_disposed) return;
      state = state.copyWith(downloaderStatus: s);
      if (s.updateOutcome != null && s.updateOutcome!.isNotEmpty) {
        toast.show(s.updateOutcome!);
      } else if (s.health.toLowerCase() == 'ok') {
        toast.show('Downloader updated');
      } else if (s.lastError.isNotEmpty) {
        toast.show(s.lastError);
      } else {
        toast.show('Update finished — still ${s.health}');
      }
    } catch (_) {
      toast.show('Update failed');
    }
  }

  Future<void> markDownloaded(int dz) async {
    if (state.downloadedDz.contains(dz)) return;
    final next = {...state.downloadedDz, dz};
    state = state.copyWith(downloadedDz: next);
    await ref.read(prefsStoreProvider).setDownloadedDz(next);
  }

  Future<void> unmarkDownloaded(int dz) async {
    if (!state.downloadedDz.contains(dz)) return;
    final next = {...state.downloadedDz}..remove(dz);
    state = state.copyWith(downloadedDz: next);
    await ref.read(prefsStoreProvider).setDownloadedDz(next);
  }

  Future<void> downloadSong(int dz, String mapKey) async {
    await ref.read(downloadQueueProvider.notifier).downloadSong(
          dz,
          mapKey,
          onDownloaded: (id) async {
            await markDownloaded(id);
            await refreshLibrary();
          },
        );
  }

  Future<void> toggleLike(Song song) async {
    final key = likeKeyFor(song);
    if (key == null) return;
    final nextLiked = !state.likes.contains(key);

    // Optimistic update (works offline too).
    final nextLikes = {...state.likes};
    if (nextLiked) {
      nextLikes.add(key);
    } else {
      nextLikes.remove(key);
    }
    final nextRows = nextLiked
        ? [
            ...state.likedRows.where((r) => r.key != key),
            LikedRow(
              key: key,
              title: song.title,
              artist: song.artist,
              album: song.album,
              cover: song.coverUrl,
              duration: song.duration,
            ),
          ]
        : state.likedRows.where((r) => r.key != key).toList();

    state = state.copyWith(likes: nextLikes, likedRows: nextRows);

    try {
      await ref.read(musicApiProvider).setLiked(song, nextLiked);
      await refreshLikes();
    } catch (_) {
      // Offline: optimistic local state preserved.
    }

    // Queue cloud sync if authenticated.
    if (ref.read(isAuthenticatedProvider)) {
      unawaited(ref.read(likesSyncProvider.notifier).syncNow());
    }
  }

  /// Deferred 6-second delete with Undo toast (mirrors `deleteSong` in `App.tsx`).
  void deleteSong(Song song) {
    final match = RegExp(r'^db-(\d+)$').firstMatch(song.id);
    if (match == null) return;
    final dbId = int.parse(match.group(1)!);
    final dz = song.deezerId ?? dzOf(song);

    _cancelDeleteTimer(song.id);
    state = state.copyWith(
      pendingDeleteIds: {...state.pendingDeleteIds, song.id},
    );
    ref.read(onTrackRemovedProvider)?.call(song.id);

    ref.read(toastProvider.notifier).show(
          'Deleted ${song.title}',
          duration: deleteUndoDuration,
          onUndo: () {
            _cancelDeleteTimer(song.id);
            final nextPending = {...state.pendingDeleteIds}..remove(song.id);
            state = state.copyWith(pendingDeleteIds: nextPending);
            if (dz != null) unawaited(markDownloaded(dz));
            unawaited(refreshLibrary());
            unawaited(refreshLikes());
          },
        );

    _deleteTimers[song.id] = Timer(deleteUndoDuration, () {
      _deleteTimers.remove(song.id);
      unawaited(_hardDelete(song.id, dbId, dz));
    });
  }

  void _cancelDeleteTimer(String songId) {
    _deleteTimers.remove(songId)?.cancel();
  }

  Future<void> _hardDelete(String songId, int dbId, int? dz) async {
    try {
      await ref.read(musicApiProvider).deleteTrack(dbId);
    } on MusicApiException catch (e) {
      if (e.message != 'already gone') {
        if (!_disposed) {
          final nextPending = {...state.pendingDeleteIds}..remove(songId);
          state = state.copyWith(pendingDeleteIds: nextPending);
          ref.read(toastProvider.notifier).show('Delete failed');
        }
        return;
      }
    } catch (_) {
      if (!_disposed) {
        final nextPending = {...state.pendingDeleteIds}..remove(songId);
        state = state.copyWith(pendingDeleteIds: nextPending);
        ref.read(toastProvider.notifier).show('Delete failed');
      }
      return;
    }

    if (_disposed) return;
    if (dz != null) await unmarkDownloaded(dz);
    await refreshLibrary();
    await refreshLikes();
    if (_disposed) return;
    final nextPending = {...state.pendingDeleteIds}..remove(songId);
    state = state.copyWith(pendingDeleteIds: nextPending);
  }

  static bool _setsEqual(Set<int> a, Set<int> b) =>
      a.length == b.length && a.every(b.contains);
}

final musicDataProvider =
    NotifierProvider<MusicDataController, MusicDataState>(
  MusicDataController.new,
);
