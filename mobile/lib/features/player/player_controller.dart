import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/api/music_api_client.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../library/music_data_controller.dart';
import '../playlists/playlists_controller.dart';
import 'audio_engine.dart';

enum RepeatMode { off, all, one }

/// Overridden in `main.dart` with the initialized `SongnestAudioHandler`.
final audioEngineProvider = Provider<AudioEngine>((ref) {
  final engine = FakeAudioEngine();
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

class PlaybackTime {
  const PlaybackTime({
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });

  final Duration position;
  final Duration duration;

  double get positionSeconds => position.inMilliseconds / 1000.0;
  double get durationSeconds => duration.inMilliseconds / 1000.0;
}

class PlaybackTimeNotifier extends Notifier<PlaybackTime> {
  @override
  PlaybackTime build() => const PlaybackTime();

  void update({Duration? position, Duration? duration}) {
    state = PlaybackTime(
      position: position ?? state.position,
      duration: duration ?? state.duration,
    );
  }
}

/// Separate clock provider so seek bars & 60fps lyrics never churn queue/track UI.
final playbackTimeProvider =
    NotifierProvider<PlaybackTimeNotifier, PlaybackTime>(
  PlaybackTimeNotifier.new,
);

class PlayerState {
  const PlayerState({
    this.queue = const [],
    this.library = const [],
    this.index = 0,
    this.pendingQueueIds = const [],
    this.upNextIds = const [],
    this.transientIds = const [],
    this.repeat = RepeatMode.off,
    this.shuffle = false,
    this.playbackStarted = false,
    this.playing = false,
    this.buffering = false,
    this.resolving = false,
    this.resolvingDz,
    this.error,
    this.sleepTimerEndsAt,
    this.sleepTimerEndOfTrack = false,
  });

  final List<Song> queue;
  final List<Song> library;
  final int index;
  final List<String> pendingQueueIds;
  final List<String> upNextIds;
  final List<String> transientIds;
  final RepeatMode repeat;
  final bool shuffle;
  final bool playbackStarted;
  final bool playing;
  final bool buffering;
  final bool resolving;
  final int? resolvingDz;
  final String? error;
  final DateTime? sleepTimerEndsAt;
  final bool sleepTimerEndOfTrack;

  bool get hasSleepTimer => sleepTimerEndOfTrack || sleepTimerEndsAt != null;

  List<Song> get combined => [...queue, ...library];

  Song? get currentTrack {
    final all = combined;
    return index >= 0 && index < all.length ? all[index] : null;
  }

  String? get activeQueueId =>
      index >= 0 && index < queue.length ? queue[index].id : null;

  int get queuedCount => pendingQueueIds.length + upNextIds.length;

  PlayerState copyWith({
    List<Song>? queue,
    List<Song>? library,
    int? index,
    List<String>? pendingQueueIds,
    List<String>? upNextIds,
    List<String>? transientIds,
    RepeatMode? repeat,
    bool? shuffle,
    bool? playbackStarted,
    bool? playing,
    bool? buffering,
    bool? resolving,
    int? resolvingDz,
    bool clearResolvingDz = false,
    String? error,
    bool clearError = false,
    DateTime? sleepTimerEndsAt,
    bool clearSleepTimer = false,
    bool? sleepTimerEndOfTrack,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      library: library ?? this.library,
      index: index ?? this.index,
      pendingQueueIds: pendingQueueIds ?? this.pendingQueueIds,
      upNextIds: upNextIds ?? this.upNextIds,
      transientIds: transientIds ?? this.transientIds,
      repeat: repeat ?? this.repeat,
      shuffle: shuffle ?? this.shuffle,
      playbackStarted: playbackStarted ?? this.playbackStarted,
      playing: playing ?? this.playing,
      buffering: buffering ?? this.buffering,
      resolving: resolving ?? this.resolving,
      resolvingDz:
          clearResolvingDz ? null : (resolvingDz ?? this.resolvingDz),
      error: clearError ? null : (error ?? this.error),
      sleepTimerEndsAt: clearSleepTimer
          ? null
          : (sleepTimerEndsAt ?? this.sleepTimerEndsAt),
      sleepTimerEndOfTrack: sleepTimerEndOfTrack ??
          (clearSleepTimer ? false : this.sleepTimerEndOfTrack),
    );
  }
}

/// Exact port of `planLibraryTracks` from `web/src/player/store.ts`.
List<String> planLibraryTracks(
  Song song,
  List<Song> library,
  bool shuffle,
  RepeatMode repeat, {
  List<String> queuedIds = const [],
  math.Random? random,
}) {
  final current = library.indexWhere((t) => t.id == song.id);
  if (current < 0 || repeat == RepeatMode.one || library.isEmpty) {
    return const [];
  }
  final queued = queuedIds.toSet();
  late List<Song> future;
  if (shuffle) {
    final rng = random ?? math.Random();
    future = library
        .where((t) => t.id != song.id && !queued.contains(t.id))
        .toList();
    for (var i = future.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final tmp = future[i];
      future[i] = future[j];
      future[j] = tmp;
    }
  } else {
    final length =
        repeat == RepeatMode.all ? library.length - 1 : library.length - current - 1;
    future = List<Song>.generate(
      length.clamp(0, library.length),
      (i) => library[(current + i + 1) % library.length],
    );
  }
  if (repeat == RepeatMode.all && !queued.contains(song.id)) {
    future = [...future, song];
  }
  return future
      .where((t) => !queued.contains(t.id))
      .map((t) => t.id)
      .toList();
}

/// Complete playback & queue state machine mirroring `web/src/player/store.ts`.
class PlayerController extends Notifier<PlayerState> {
  final List<StreamSubscription<dynamic>> _subs = [];
  int _generation = 0;
  int _retriesLeft = 1;
  bool _restoreAttempted = false;
  DateTime _lastPersistedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;
  Timer? _sleepTimer;
  final Set<String> _preresolvingIds = {};
  bool _fetchingRadio = false;

  AudioEngine get _engine => ref.read(audioEngineProvider);

  @override
  PlayerState build() {
    final engine = ref.read(audioEngineProvider);

    _subs.add(engine.playingStream.listen((playing) {
      if (_disposed) return;
      if (playing && !state.playbackStarted) {
        unawaited(engine.pause());
        return;
      }
      state = state.copyWith(
        playing: playing,
        buffering: playing ? false : state.buffering,
      );
      if (!playing) persistPlaybackPosition(force: true);
    }));

    _subs.add(engine.bufferingStream.listen((buf) {
      if (_disposed) return;
      state = state.copyWith(buffering: buf);
    }));

    _subs.add(engine.positionStream.listen((pos) {
      if (_disposed) return;
      ref.read(playbackTimeProvider.notifier).update(position: pos);
      persistPlaybackPosition();
      _maybePreresolveNext(pos, engine.duration);
    }));

    _subs.add(engine.durationStream.listen((dur) {
      if (_disposed) return;
      ref.read(playbackTimeProvider.notifier).update(duration: dur);
    }));

    _subs.add(engine.completedStream.listen((_) {
      if (_disposed) return;
      if (state.sleepTimerEndOfTrack) {
        cancelSleepTimer(silent: true);
        unawaited(engine.pause());
        ref.read(toastProvider.notifier).show('Sleep timer paused playback');
        return;
      }
      if (state.repeat == RepeatMode.one) {
        unawaited(engine.seek(Duration.zero));
        unawaited(engine.play());
      } else {
        next(manual: false);
      }
    }));

    _subs.add(engine.errorStream.listen((_) {
      if (_disposed) return;
      _recoverStream();
    }));

    _subs.add(engine.skipNextRequestStream.listen((_) {
      if (!_disposed) next(manual: true);
    }));

    _subs.add(engine.skipPrevRequestStream.listen((_) {
      if (!_disposed) prev();
    }));

    // Keep library synced with MusicDataController.
    ref.listen<List<Song>>(
      musicDataProvider.select((s) => s.library),
      (_, tracks) {
        setLibrary(tracks);
        restoreLastPlayback();
      },
    );

    ref.onDispose(() {
      _disposed = true;
      _sleepTimer?.cancel();
      for (final s in _subs) {
        unawaited(s.cancel());
      }
      _subs.clear();
    });

    return const PlayerState();
  }

  void setLibrary(List<Song> tracks) {
    final cur = state.currentTrack;
    final total = state.queue.length + tracks.length;
    var nextIndex = total == 0 ? 0 : math.min(state.index, total - 1);
    if (cur != null) {
      final at = [...state.queue, ...tracks].indexWhere((t) => t.id == cur.id);
      if (at >= 0) nextIndex = at;
    }
    final currentInLibrary = cur != null &&
        state.index >= state.queue.length &&
        state.library.any((t) => t.id == cur.id);
    final queuedIds = state.pendingQueueIds
        .where((id) => !state.transientIds.contains(id))
        .toList();
    final nextUpIds = currentInLibrary
        ? planLibraryTracks(
            cur,
            tracks,
            state.shuffle,
            state.repeat,
            queuedIds: queuedIds,
          )
        : state.upNextIds
            .where((id) =>
                tracks.any((t) => t.id == id) && !queuedIds.contains(id))
            .toList();

    state = state.copyWith(
      library: tracks,
      index: nextIndex,
      upNextIds: nextUpIds,
    );
  }

  void restoreLastPlayback() {
    if (state.playbackStarted || _restoreAttempted) return;
    final saved = ref.read(prefsStoreProvider).getLastPlayback();
    if (saved == null) return;

    final libIdx = state.library.indexWhere(
      (t) =>
          t.id == saved.trackId ||
          (saved.song.deezerId != null && t.deezerId == saved.song.deezerId),
    );
    if (libIdx >= 0) {
      final track = state.library[libIdx];
      if (track.streamUrl.isNotEmpty) {
        _restoreAttempted = true;
        state = state.copyWith(
          pendingQueueIds: const [],
          upNextIds: planLibraryTracks(
            track,
            state.library,
            state.shuffle,
            state.repeat,
          ),
        );
        final clampSec = math.min(
          saved.positionSeconds,
          math.max(0.0, track.duration - 1.0),
        );
        // Never auto-play on cold restore — just load the track at the saved
        // position so the notification shows the last song without surprising
        // the user with audio on app launch or phone restart.
        unawaited(_loadAt(
          state.queue.length + libIdx,
          startAt: Duration(milliseconds: (clampSec * 1000).round()),
          autoPlay: false,
        ));
        return;
      }
    }

    // Track not in library with a stream URL — try to show it in the UI
    // without resolving/playing. Only resolve if the user manually taps play.
    final dz = saved.song.deezerId ?? dzOf(saved.song);
    if (dz == null) return;
    _restoreAttempted = true;
  }

  void playSong(Song song) {
    if (song.streamUrl.isNotEmpty) {
      playTrack(song);
      return;
    }
    final dz = song.deezerId ?? dzOf(song);
    if (dz != null) {
      unawaited(playDz(dz, hint: song));
    } else {
      playTrack(song);
    }
  }

  /// Play a list of tracks (e.g., from a Playlist, Album, Artist, or Trending),
  /// optionally shuffled: starts the first song right away and queues the rest.
  void playTrackList(List<Song> tracks, {bool shuffle = false}) {
    if (tracks.isEmpty) return;
    final list = [...tracks];
    if (shuffle && list.length > 1) {
      list.shuffle(math.Random());
    }
    final first = list.first;
    final rest = list.skip(1).toList();
    state = state.copyWith(
      queue: rest,
      pendingQueueIds: rest.map((t) => t.id).toList(),
      transientIds: const [],
      upNextIds: const [],
      shuffle: shuffle ? true : state.shuffle,
    );
    playSong(first);
  }

  void playTrack(Song song) {
    final queueIndex = state.queue.indexWhere((t) => t.id == song.id);
    final libraryIndex = state.library.indexWhere((t) => t.id == song.id);
    final idx = state.pendingQueueIds.contains(song.id) && queueIndex >= 0
        ? queueIndex
        : libraryIndex >= 0
            ? state.queue.length + libraryIndex
            : queueIndex;

    if (idx >= 0) {
      final nextPending =
          state.pendingQueueIds.where((id) => id != song.id).toList();
      final libTrack = idx >= state.queue.length
          ? state.library[idx - state.queue.length]
          : null;
      state = state.copyWith(
        pendingQueueIds: nextPending,
        upNextIds: libTrack != null
            ? planLibraryTracks(
                libTrack,
                state.library,
                state.shuffle,
                state.repeat,
                queuedIds: nextPending,
              )
            : state.upNextIds,
      );
      unawaited(_loadAt(idx));
      return;
    }

    // Play-now transient head placeholder (hidden from Up Next).
    state = state.copyWith(
      queue: [song, ...state.queue],
      transientIds: [...state.transientIds, song.id],
      upNextIds: const [],
    );
    unawaited(_loadAt(0));
  }

  Future<void> playDz(
    int dz, {
    Song? hint,
    bool fresh = false,
    double startAtSeconds = 0,
  }) async {
    final g = ++_generation;
    final previousTrack = state.currentTrack;
    final previousPosition = _engine.position;
    final wasPlaying = state.playing;
    final switchingTracks = hint != null && previousTrack?.id != hint.id;

    if (switchingTracks) {
      unawaited(_engine.pause());
      state = state.copyWith(playing: false, buffering: false);
    }

    if (hint != null) {
      final filteredQueue = state.queue
          .where((t) =>
              t.streamUrl.isNotEmpty || !state.transientIds.contains(t.id))
          .toList();
      final liveIds = filteredQueue.map((t) => t.id).toSet();
      final queueIndex = filteredQueue.indexWhere((t) => t.id == hint.id);
      final libraryIndex = state.library.indexWhere((t) => t.id == hint.id);
      final targetIndex =
          state.pendingQueueIds.contains(hint.id) && queueIndex >= 0
              ? queueIndex
              : libraryIndex >= 0
                  ? filteredQueue.length + libraryIndex
                  : queueIndex;
      final nextPending =
          state.pendingQueueIds.where((id) => id != hint.id).toList();

      if (targetIndex >= 0) {
        final libTrack = targetIndex >= filteredQueue.length && libraryIndex >= 0
            ? state.library[libraryIndex]
            : null;
        state = state.copyWith(
          queue: filteredQueue,
          index: targetIndex,
          transientIds:
              state.transientIds.where(liveIds.contains).toList(),
          pendingQueueIds: nextPending,
          upNextIds: libTrack != null
              ? planLibraryTracks(
                  libTrack,
                  state.library,
                  state.shuffle,
                  state.repeat,
                  queuedIds: nextPending,
                )
              : state.upNextIds,
          resolving: true,
          resolvingDz: dz,
          clearError: true,
        );
      } else {
        state = state.copyWith(
          queue: [hint, ...filteredQueue],
          index: 0,
          transientIds: [
            ...state.transientIds.where(liveIds.contains),
            hint.id,
          ],
          pendingQueueIds: nextPending,
          upNextIds: const [],
          resolving: true,
          resolvingDz: dz,
          clearError: true,
        );
      }
    } else {
      state = state.copyWith(
        resolving: true,
        resolvingDz: dz,
        clearError: true,
      );
    }

    Song resolved;
    try {
      resolved = await ref.read(musicApiProvider).resolveTrack(dz, fresh: fresh);
    } catch (e) {
      if (_disposed || g != _generation) return;
      final pid = 'dz-$dz';
      final cur = state.currentTrack;
      final nextQ = state.queue
          .where((t) => !(t.id == pid && state.transientIds.contains(t.id)))
          .toList();
      final prevIdx = switchingTracks && previousTrack != null
          ? [...nextQ, ...state.library]
              .indexWhere((t) => t.id == previousTrack.id)
          : -1;
      var nextIndex = prevIdx;
      if (nextIndex < 0 && cur != null) {
        final qi = nextQ.indexWhere((t) => t.id == cur.id);
        nextIndex =
            qi >= 0 ? qi : nextQ.length + (state.index - state.queue.length);
      } else if (nextIndex < 0) {
        nextIndex = 0;
      }
      final total = nextQ.length + state.library.length;
      final customUrl = ref.read(backendModeProvider) == BackendMode.customServer
          ? ref.read(prefsStoreProvider).getMusicServerUrl()
          : null;
      final errMsg = friendlyNetworkError(e, customServerUrl: customUrl);
      state = state.copyWith(
        queue: nextQ,
        transientIds: state.transientIds.where((id) => id != pid).toList(),
        index: total == 0 ? 0 : nextIndex.clamp(0, total - 1),
        resolving: false,
        clearResolvingDz: true,
        buffering: false,
        playing: false,
        error: errMsg,
      );
      ref.read(toastProvider.notifier).show(errMsg);
      if (switchingTracks && prevIdx >= 0 && wasPlaying) {
        await _loadAt(prevIdx, startAt: previousPosition);
        state = state.copyWith(error: errMsg);
      }
      return;
    }

    if (_disposed || g != _generation) return;
    final resolvedQIdx = state.queue.indexWhere((t) => t.id == resolved.id);
    final resolvedLIdx = state.library.indexWhere((t) => t.id == resolved.id);
    final at = state.pendingQueueIds.contains(resolved.id) && resolvedQIdx >= 0
        ? resolvedQIdx
        : resolvedLIdx >= 0
            ? state.queue.length + resolvedLIdx
            : resolvedQIdx;

    if (at >= 0) {
      final nextQ = [...state.queue];
      if (resolvedQIdx >= 0) nextQ[resolvedQIdx] = resolved;
      state = state.copyWith(
        queue: nextQ,
        resolving: false,
        clearResolvingDz: true,
      );
      await _loadAt(
        at,
        startAt: Duration(milliseconds: (startAtSeconds * 1000).round()),
      );
    } else {
      state = state.copyWith(resolving: false, clearResolvingDz: true);
      playTrack(resolved);
    }
  }

  /// Force a fresh YouTube search for the current song ("Not the right song?").
  Future<void> retryMatch() async {
    final cur = state.currentTrack;
    final dz = cur != null ? (cur.deezerId ?? dzOf(cur)) : null;
    if (cur == null || dz == null) return;
    ref.read(toastProvider.notifier).show('Searching for a better match…');
    await playDz(dz, hint: cur, fresh: true);
  }

  void addToQueue(Song song) {
    final already = state.pendingQueueIds.contains(song.id);
    enqueue(song);
    if (!already) {
      ref.read(toastProvider.notifier).show('Added to queue');
    }
    final dz = song.deezerId ?? dzOf(song);
    if (dz == null || song.streamUrl.isNotEmpty) return;

    ref.read(musicApiProvider).resolveTrack(dz).then((full) {
      if (!_disposed) swapQueued(song.id, full);
    }).catchError((_) {
      if (_disposed) return;
      if (!already) removeFromQueue(song.id);
      ref.read(toastProvider.notifier).show("Couldn't add to queue — try again");
    });
  }

  void enqueue(Song song) {
    if (state.queue.any((t) => t.id == song.id)) {
      if (state.transientIds.contains(song.id)) {
        state = state.copyWith(
          transientIds:
              state.transientIds.where((id) => id != song.id).toList(),
          pendingQueueIds: [...state.pendingQueueIds, song.id],
          upNextIds: state.upNextIds.where((id) => id != song.id).toList(),
        );
      } else if (!state.pendingQueueIds.contains(song.id)) {
        state = state.copyWith(
          pendingQueueIds: [...state.pendingQueueIds, song.id],
          upNextIds: state.upNextIds.where((id) => id != song.id).toList(),
        );
      }
      return;
    }

    final cur = state.currentTrack;
    final nextQ = [...state.queue, song];
    var nextIndex = state.index;
    if (cur != null && state.index >= state.queue.length) {
      nextIndex = state.index + 1;
    }
    state = state.copyWith(
      queue: nextQ,
      index: nextIndex,
      pendingQueueIds: [...state.pendingQueueIds, song.id],
      upNextIds: state.upNextIds.where((id) => id != song.id).toList(),
    );
  }

  void swapQueued(String id, Song resolved) {
    final qi = state.queue.indexWhere((t) => t.id == id);
    if (qi < 0) return;
    final next = [...state.queue];
    next[qi] = resolved;
    state = state.copyWith(queue: next);
  }

  void setQueueOrder(List<Song> orderedPending) {
    final cur = state.currentTrack;
    final pendingSet = state.pendingQueueIds.toSet();
    final historical =
        state.queue.where((t) => !pendingSet.contains(t.id)).toList();
    final filtered =
        orderedPending.where((t) => pendingSet.contains(t.id)).toList();
    final nextQ = [...historical, ...filtered];

    var nextIndex = state.index;
    if (cur != null) {
      final qi = nextQ.indexWhere((t) => t.id == cur.id);
      if (qi >= 0) {
        nextIndex = qi;
      } else {
        final li = state.library.indexWhere((t) => t.id == cur.id);
        if (li >= 0) nextIndex = nextQ.length + li;
      }
    }
    state = state.copyWith(
      queue: nextQ,
      pendingQueueIds: filtered.map((t) => t.id).toList(),
      index: nextIndex,
    );
  }

  void removeFromQueue(String id) {
    final qi = state.queue.indexWhere((t) => t.id == id);
    if (qi < 0) {
      // If a library track was deleted while playing, advance or pause.
      if (state.currentTrack?.id == id) {
        if (state.combined.length <= 1) {
          unawaited(_engine.pause());
        } else {
          next(manual: true);
        }
      }
      return;
    }
    final nextQ = state.queue.where((t) => t.id != id).toList();
    final liveTransient = state.transientIds.where((t) => t != id).toList();
    final nextPending = state.pendingQueueIds.where((t) => t != id).toList();

    if (qi != state.index) {
      state = state.copyWith(
        queue: nextQ,
        transientIds: liveTransient,
        pendingQueueIds: nextPending,
        index: qi < state.index ? math.max(0, state.index - 1) : state.index,
      );
      return;
    }

    final total = nextQ.length + state.library.length;
    if (total == 0 || state.index >= total) {
      unawaited(_engine.stop());
      state = state.copyWith(
        queue: nextQ,
        transientIds: liveTransient,
        pendingQueueIds: nextPending,
        index: 0,
        playing: false,
        buffering: false,
        playbackStarted: false,
      );
      return;
    }

    state = state.copyWith(
      queue: nextQ,
      transientIds: liveTransient,
      pendingQueueIds: nextPending,
    );
    unawaited(_loadAt(state.index));
  }

  void playQueuedOrUpcoming(String id) {
    Song? found;
    if (state.pendingQueueIds.contains(id)) {
      found = state.queue.cast<Song?>().firstWhere(
            (t) => t?.id == id,
            orElse: () => null,
          );
    } else if (state.upNextIds.contains(id)) {
      found = state.library.cast<Song?>().firstWhere(
            (t) => t?.id == id,
            orElse: () => null,
          );
    } else {
      found = state.queue.cast<Song?>().firstWhere(
            (t) => t?.id == id,
            orElse: () => state.library.cast<Song?>().firstWhere(
                  (t) => t?.id == id,
                  orElse: () => null,
                ),
          );
    }
    if (found != null) playSong(found);
  }

  void toggle() {
    state = state.copyWith(clearError: true);
    if (state.playing) {
      unawaited(_engine.pause());
    } else {
      state = state.copyWith(playbackStarted: true);
      unawaited(_engine.play());
    }
  }

  void next({required bool manual}) {
    final total = state.queue.length + state.library.length;
    if (total == 0) return;
    final cur = state.currentTrack;

    if (state.pendingQueueIds.isNotEmpty) {
      final pendingId = state.pendingQueueIds.first;
      final remaining = state.pendingQueueIds.sublist(1);
      final qi = state.queue.indexWhere((t) => t.id == pendingId);
      state = state.copyWith(pendingQueueIds: remaining);
      if (qi >= 0) {
        final track = state.queue[qi];
        if (track.streamUrl.isEmpty) {
          final dz = track.deezerId ?? dzOf(track);
          if (dz != null) {
            unawaited(playDz(dz, hint: track));
            return;
          }
        }
        unawaited(_loadAt(qi));
        return;
      }
    }

    final libNextIds = state.upNextIds.isEmpty &&
            manual &&
            state.repeat == RepeatMode.one &&
            cur != null
        ? planLibraryTracks(cur, state.library, state.shuffle, RepeatMode.off)
        : state.upNextIds;

    if (libNextIds.isNotEmpty) {
      final nextId = libNextIds.first;
      final li = state.library.indexWhere((t) => t.id == nextId);
      if (li >= 0) {
        var following = libNextIds.sublist(1);
        if (following.isEmpty && state.repeat == RepeatMode.all) {
          following = planLibraryTracks(
            state.library[li],
            state.library,
            state.shuffle,
            state.repeat,
            queuedIds: state.pendingQueueIds,
          );
        }
        state = state.copyWith(upNextIds: following);
        unawaited(_loadAt(state.queue.length + li));
        return;
      }
    }

    if (!manual && state.repeat == RepeatMode.off) {
      if (cur != null &&
          ref.read(autoplayRadioProvider) &&
          !_fetchingRadio &&
          ref.read(backendModeProvider) == BackendMode.standalone) {
        unawaited(_triggerAutoplayRadio(cur));
        return;
      }
      unawaited(_engine.pause());
      return;
    }

    if (state.shuffle && total > 1) {
      final rng = math.Random();
      var j = state.index;
      while (j == state.index) {
        j = rng.nextInt(total);
      }
      unawaited(_loadAt(j));
      return;
    }

    unawaited(_loadAt((state.index + 1) % total));
  }

  void prev() {
    final total = state.queue.length + state.library.length;
    if (total == 0) return;
    if (_engine.position.inMilliseconds > 3000) {
      unawaited(_engine.seek(Duration.zero));
      return;
    }
    final prevIdx = (state.index - 1 + total) % total;
    final previous = state.combined[prevIdx];
    if (prevIdx >= state.queue.length) {
      state = state.copyWith(
        upNextIds: planLibraryTracks(
          previous,
          state.library,
          state.shuffle,
          state.repeat,
          queuedIds: state.pendingQueueIds,
        ),
      );
    }
    unawaited(_loadAt(prevIdx));
  }

  void seekToRatio(double ratio) {
    final dur = _engine.duration.inMilliseconds > 0
        ? _engine.duration
        : Duration(seconds: state.currentTrack?.duration ?? 0);
    if (dur.inMilliseconds <= 0) return;
    final target = Duration(
      milliseconds: (ratio.clamp(0.0, 1.0) * dur.inMilliseconds).round(),
    );
    unawaited(_engine.seek(target));
    ref.read(playbackTimeProvider.notifier).update(position: target);
  }

  void seekToMs(int ms) {
    final target = Duration(milliseconds: ms.clamp(0, 1 << 30));
    unawaited(_engine.seek(target));
    ref.read(playbackTimeProvider.notifier).update(position: target);
  }

  void cycleRepeat() {
    final nextRepeat = switch (state.repeat) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    final cur = state.currentTrack;
    final nextUp = cur != null && state.index >= state.queue.length
        ? planLibraryTracks(
            cur,
            state.library,
            state.shuffle,
            nextRepeat,
            queuedIds: state.pendingQueueIds,
          )
        : state.upNextIds;
    state = state.copyWith(repeat: nextRepeat, upNextIds: nextUp);
  }

  void toggleShuffle() {
    final nextShuffle = !state.shuffle;
    final cur = state.currentTrack;
    final nextUp = cur != null && state.index >= state.queue.length
        ? planLibraryTracks(
            cur,
            state.library,
            nextShuffle,
            state.repeat,
            queuedIds: state.pendingQueueIds,
          )
        : state.upNextIds;
    state = state.copyWith(shuffle: nextShuffle, upNextIds: nextUp);
  }

  void persistPlaybackPosition({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastPersistedAt).inMilliseconds < 3000) {
      return;
    }
    final track = state.currentTrack;
    if (track == null) return;
    _lastPersistedAt = now;
    unawaited(
      ref.read(prefsStoreProvider).setLastPlayback(
            SavedPlayback(
              trackId: track.id,
              positionSeconds: _engine.position.inMilliseconds / 1000.0,
              song: track,
              wasPlaying: _engine.isPlaying,
            ),
          ),
    );
  }

  Future<void> _loadAt(
    int idx, {
    Duration startAt = Duration.zero,
    bool autoPlay = true,
  }) async {
    ++_generation;
    final all = state.combined;
    if (idx < 0 || idx >= all.length) {
      state = state.copyWith(
        playing: false,
        buffering: false,
        playbackStarted: false,
      );
      _pruneTransient();
      return;
    }
    final track = all[idx];
    if (track.streamUrl.isEmpty) {
      final dz = track.deezerId ?? dzOf(track);
      if (dz != null) {
        await playDz(
          dz,
          hint: track,
          startAtSeconds: startAt.inMilliseconds / 1000.0,
        );
        return;
      }
      unawaited(_engine.pause());
      state = state.copyWith(
        playing: false,
        buffering: false,
        error: 'That track has no playable audio.',
      );
      return;
    }

    _retriesLeft = 1;
    state = state.copyWith(
      index: idx,
      clearError: true,
      playbackStarted: autoPlay ? true : state.playbackStarted,
      buffering: autoPlay && !track.id.startsWith('db-'),
    );
    ref.read(playbackTimeProvider.notifier).update(
          position: startAt,
          duration: Duration(seconds: track.duration),
        );
    persistPlaybackPosition(force: true);
    if (autoPlay) {
      unawaited(ref.read(playlistsProvider.notifier).recordPlayed(track));
      await _engine.loadAndPlay(track, startAt: startAt);
    } else {
      await _engine.loadOnly(track, startAt: startAt);
    }
    _pruneTransient();
  }

  void _recoverStream() {
    if (_retriesLeft <= 0) {
      const msg = 'Stream failed. Check connection or try another track.';
      state = state.copyWith(
        buffering: false,
        playing: false,
        error: msg,
      );
      ref.read(toastProvider.notifier).show(msg);
      return;
    }
    _retriesLeft--;
    final track = state.currentTrack;
    if (track == null) return;
    final resumeAt = _engine.position;
    final dz = track.deezerId ?? dzOf(track);
    if (track.streamUrl.startsWith('http') && dz != null) {
      final g = _generation;
      state = state.copyWith(buffering: true, clearError: true);
      unawaited(
        ref
            .read(musicApiProvider)
            .resolveTrack(dz, fresh: true)
            .then((freshSong) async {
          if (_disposed || g != _generation) return;
          final nextQ = [...state.queue];
          final qi = nextQ.indexWhere((t) => t.id == track.id);
          if (qi >= 0) {
            nextQ[qi] = freshSong;
            state = state.copyWith(queue: nextQ);
          }
          await _engine.loadAndPlay(freshSong, startAt: resumeAt);
        }).catchError((_) {
          if (_disposed || g != _generation) return;
          const msg = 'Stream failed. Check connection or try another track.';
          state = state.copyWith(
            buffering: false,
            playing: false,
            error: msg,
          );
          ref.read(toastProvider.notifier).show(msg);
        }),
      );
      return;
    }
    if (track.streamUrl.isNotEmpty) {
      state = state.copyWith(buffering: true);
      unawaited(_engine.loadAndPlay(track, startAt: resumeAt));
    }
  }

  /// Pre-resolve the next queued track's audio stream ~15s before the current
  /// track ends so transitions feel instantaneous.
  void _maybePreresolveNext(Duration pos, Duration dur) {
    if (dur.inSeconds < 20) return;
    final remaining = dur - pos;
    if (remaining.inSeconds > 15 || remaining.inSeconds < 1) return;
    if (state.pendingQueueIds.isEmpty) return;

    final nextId = state.pendingQueueIds.first;
    if (_preresolvingIds.contains(nextId)) return;
    final nextSong = state.queue.cast<Song?>().firstWhere(
          (t) => t?.id == nextId,
          orElse: () => null,
        );
    if (nextSong == null || nextSong.streamUrl.isNotEmpty) return;
    final dz = nextSong.deezerId ?? dzOf(nextSong);
    if (dz == null) return;

    _preresolvingIds.add(nextId);
    unawaited(
      ref.read(musicApiProvider).resolveTrack(dz).then((full) {
        if (!_disposed) swapQueued(nextId, full);
      }).catchError((_) {
        // Silent background pre-resolve failure; normal resolve will retry on play.
      }).whenComplete(() {
        _preresolvingIds.remove(nextId);
      }),
    );
  }

  /// Smart Autoplay Radio: queues related tracks when playback reaches the end.
  Future<void> _triggerAutoplayRadio(Song seed) async {
    _fetchingRadio = true;
    try {
      final hits = await ref.read(deezerClientProvider).fetchRelatedTracks(seed);
      if (_disposed) return;
      final existingIds = {
        seed.id,
        ...state.queue.map((t) => t.id),
      };
      final songs = hits
          .map((h) => h.toSong())
          .where((s) => !existingIds.contains(s.id))
          .take(10)
          .toList();
      if (songs.isEmpty) {
        await _engine.pause();
        return;
      }
      ref
          .read(toastProvider.notifier)
          .show('Radio: playing songs similar to ${seed.artist}');
      playTrackList(songs);
    } catch (_) {
      if (!_disposed) await _engine.pause();
    } finally {
      _fetchingRadio = false;
    }
  }

  // --- Sleep Timer & System Equalizer ---

  void setSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    final endsAt = DateTime.now().add(duration);
    state = state.copyWith(
      sleepTimerEndsAt: endsAt,
      sleepTimerEndOfTrack: false,
    );
    _sleepTimer = Timer(duration, () {
      if (_disposed) return;
      state = state.copyWith(clearSleepTimer: true);
      unawaited(_engine.pause());
      ref.read(toastProvider.notifier).show('Sleep timer paused playback');
    });
    ref
        .read(toastProvider.notifier)
        .show('Sleep timer set for ${duration.inMinutes} min');
  }

  void setSleepTimerEndOfTrack() {
    _sleepTimer?.cancel();
    state = state.copyWith(
      clearSleepTimer: true,
      sleepTimerEndOfTrack: true,
    );
    ref
        .read(toastProvider.notifier)
        .show('Playback will pause after this track');
  }

  void cancelSleepTimer({bool silent = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    state = state.copyWith(clearSleepTimer: true);
    if (!silent) {
      ref.read(toastProvider.notifier).show('Sleep timer turned off');
    }
  }

  Future<void> openSystemEqualizer() async {
    final ok = await ref.read(equalizerChannelProvider).openSystemEqualizer(
          audioSessionId: _engine.androidAudioSessionId,
        );
    if (!ok) {
      ref
          .read(toastProvider.notifier)
          .show('No system equalizer found on this device');
    }
  }

  void _pruneTransient() {
    if (state.transientIds.isEmpty) return;
    final cur = state.currentTrack;
    final nextQ = state.queue
        .where((t) => !state.transientIds.contains(t.id) || t.id == cur?.id)
        .toList();
    if (nextQ.length == state.queue.length) return;
    final keep = nextQ.map((t) => t.id).toSet();
    var nextIndex = 0;
    if (cur != null) {
      final qi = nextQ.indexWhere((t) => t.id == cur.id);
      nextIndex =
          qi >= 0 ? qi : nextQ.length + (state.index - state.queue.length);
    }
    final total = nextQ.length + state.library.length;
    state = state.copyWith(
      queue: nextQ,
      transientIds: state.transientIds.where(keep.contains).toList(),
      index: total == 0 ? 0 : nextIndex.clamp(0, total - 1),
    );
  }
}

final playerProvider = NotifierProvider<PlayerController, PlayerState>(
  PlayerController.new,
);
