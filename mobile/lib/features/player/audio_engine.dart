import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/models/music_models.dart';

/// Playback engine interface decoupled from `just_audio` / `audio_service` so
/// unit & widget tests run deterministically without platform channels.
abstract class AudioEngine {
  Stream<bool> get playingStream;
  Stream<bool> get bufferingStream;
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<void> get completedStream;
  Stream<String> get errorStream;
  Stream<void> get skipNextRequestStream;
  Stream<void> get skipPrevRequestStream;

  Duration get position;
  Duration get duration;
  bool get isPlaying;
  int? get androidAudioSessionId;

  Future<void> loadAndPlay(Song track, {Duration startAt = Duration.zero});
  Future<void> loadOnly(Song track, {Duration startAt = Duration.zero});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> dispose();
}

/// Real Android background playback engine powered by `audio_service` +
/// `just_audio` + `audio_session` (MediaSession lockscreen & notification).
class SongnestAudioHandler extends BaseAudioHandler
    with SeekHandler
    implements AudioEngine {
  SongnestAudioHandler._(this._player) {
    _bindPlayerStreams();
  }

  final AudioPlayer _player;

  final _playingCtrl = StreamController<bool>.broadcast();
  final _bufferingCtrl = StreamController<bool>.broadcast();
  final _positionCtrl = StreamController<Duration>.broadcast();
  final _durationCtrl = StreamController<Duration>.broadcast();
  final _completedCtrl = StreamController<void>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();
  final _skipNextCtrl = StreamController<void>.broadcast();
  final _skipPrevCtrl = StreamController<void>.broadcast();

  final List<StreamSubscription<dynamic>> _subs = [];
  Duration _lastPosition = Duration.zero;
  Duration _lastDuration = Duration.zero;
  bool _lastPlaying = false;

  static Future<SongnestAudioHandler> init() async {
    final player = AudioPlayer();
    final handler = await AudioService.init(
      builder: () => SongnestAudioHandler._(player),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.songnest.app.playback',
        androidNotificationChannelName: 'Songnest Playback',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: false,
      ),
    );
    // AudioSession config is best-effort — notification controls work without it.
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      session.becomingNoisyEventStream.listen((_) => handler.pause());
    } catch (_) {}
    return handler;
  }

  void _bindPlayerStreams() {
    _subs.add(_player.playingStream.listen((playing) {
      _lastPlaying = playing;
      _playingCtrl.add(playing);
      _broadcastPlaybackState();
    }));

    _subs.add(_player.processingStateStream.listen((proc) {
      final isBuf = proc == ProcessingState.loading ||
          proc == ProcessingState.buffering;
      _bufferingCtrl.add(isBuf);
      if (proc == ProcessingState.completed) {
        _completedCtrl.add(null);
      }
      _broadcastPlaybackState();
    }));

    _subs.add(_player.positionStream.listen((pos) {
      _lastPosition = pos;
      _positionCtrl.add(pos);
    }));

    _subs.add(_player.durationStream.listen((dur) {
      _lastDuration = dur ?? Duration.zero;
      _durationCtrl.add(_lastDuration);
      final current = mediaItem.value;
      if (current != null && dur != null) {
        mediaItem.add(current.copyWith(duration: dur));
      }
    }));

    _subs.add(_player.playbackEventStream.listen(
      (_) => _broadcastPlaybackState(),
      onError: (Object e, StackTrace _) {
        _errorCtrl.add(e.toString());
      },
    ));
  }

  void _broadcastPlaybackState() {
    final proc = _player.processingState;
    final playing = _player.playing;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.playPause,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (proc) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
      ),
    );
  }

  @override
  Stream<bool> get playingStream => _playingCtrl.stream;

  @override
  Stream<bool> get bufferingStream => _bufferingCtrl.stream;

  @override
  Stream<Duration> get positionStream => _positionCtrl.stream;

  @override
  Stream<Duration> get durationStream => _durationCtrl.stream;

  @override
  Stream<void> get completedStream => _completedCtrl.stream;

  @override
  Stream<String> get errorStream => _errorCtrl.stream;

  @override
  Stream<void> get skipNextRequestStream => _skipNextCtrl.stream;

  @override
  Stream<void> get skipPrevRequestStream => _skipPrevCtrl.stream;

  @override
  Duration get position => _lastPosition;

  @override
  Duration get duration => _lastDuration;

  @override
  bool get isPlaying => _lastPlaying;

  @override
  int? get androidAudioSessionId => _player.androidAudioSessionId;

  @override
  Future<void> loadAndPlay(
    Song track, {
    Duration startAt = Duration.zero,
  }) async {
    mediaItem.add(
      MediaItem(
        id: track.id,
        title: track.title,
        artist: track.artist,
        album: track.album,
        duration: track.duration > 0 ? Duration(seconds: track.duration) : null,
        artUri:
            track.coverUrl.isNotEmpty ? Uri.tryParse(track.coverUrl) : null,
      ),
    );
    try {
      if (track.streamUrl.startsWith('file://')) {
        await _player.setFilePath(
          track.streamUrl.substring(7),
          initialPosition: startAt,
        );
      } else if (track.streamUrl.startsWith('/')) {
        await _player.setFilePath(track.streamUrl, initialPosition: startAt);
      } else {
        await _player.setUrl(
          track.streamUrl,
          headers: track.streamHeaders.isNotEmpty ? track.streamHeaders : null,
          initialPosition: startAt,
        );
      }
      // AudioPlayer.play() completes only when playback ends/pauses, so start
      // it unawaited while forwarding real playback errors.
      unawaited(
        _player.play().catchError((Object e) {
          if (e is! PlayerInterruptedException && !_errorCtrl.isClosed) {
            _errorCtrl.add(e.toString());
          }
        }),
      );
    } on PlayerInterruptedException {
      // Rapid track switch interrupted loading the previous track; not an error.
    } catch (e) {
      if (!_errorCtrl.isClosed) _errorCtrl.add(e.toString());
    }
  }

  @override
  Future<void> loadOnly(
    Song track, {
    Duration startAt = Duration.zero,
  }) async {
    mediaItem.add(
      MediaItem(
        id: track.id,
        title: track.title,
        artist: track.artist,
        album: track.album,
        duration: track.duration > 0 ? Duration(seconds: track.duration) : null,
        artUri:
            track.coverUrl.isNotEmpty ? Uri.tryParse(track.coverUrl) : null,
      ),
    );
    try {
      if (track.streamUrl.startsWith('file://')) {
        await _player.setFilePath(
          track.streamUrl.substring(7),
          initialPosition: startAt,
        );
      } else if (track.streamUrl.startsWith('/')) {
        await _player.setFilePath(track.streamUrl, initialPosition: startAt);
      } else {
        await _player.setUrl(
          track.streamUrl,
          headers: track.streamHeaders.isNotEmpty ? track.streamHeaders : null,
          initialPosition: startAt,
        );
      }
      // Defensive: some OEM ROMs auto-resume MediaSession playback on load.
      await _player.pause();
    } on PlayerInterruptedException {
      // Rapid track switch interrupted loading; not an error.
    } catch (e) {
      if (!_errorCtrl.isClosed) _errorCtrl.add(e.toString());
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> skipToNext() async {
    _skipNextCtrl.add(null);
  }

  @override
  Future<void> skipToPrevious() async {
    _skipPrevCtrl.add(null);
  }

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _player.dispose();
    await _playingCtrl.close();
    await _bufferingCtrl.close();
    await _positionCtrl.close();
    await _durationCtrl.close();
    await _completedCtrl.close();
    await _errorCtrl.close();
    await _skipNextCtrl.close();
    await _skipPrevCtrl.close();
  }
}

/// Real `just_audio` fallback engine used if `AudioService.init` fails on an
/// OEM Android ROM, so audio still plays through device speakers instead of
/// falling back to a silent test mock.
class DirectJustAudioEngine implements AudioEngine {
  DirectJustAudioEngine() : _player = AudioPlayer() {
    _initAudioSession();
    _subs.add(_player.playingStream.listen((playing) {
      _lastPlaying = playing;
      _playingCtrl.add(playing);
    }));
    _subs.add(_player.processingStateStream.listen((proc) {
      _bufferingCtrl.add(
        proc == ProcessingState.loading || proc == ProcessingState.buffering,
      );
      if (proc == ProcessingState.completed) {
        _completedCtrl.add(null);
      }
    }));
    _subs.add(_player.positionStream.listen((pos) {
      _lastPosition = pos;
      _positionCtrl.add(pos);
    }));
    _subs.add(_player.durationStream.listen((dur) {
      _lastDuration = dur ?? Duration.zero;
      _durationCtrl.add(_lastDuration);
    }));
    _subs.add(_player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace _) => _errorCtrl.add(e.toString()),
    ));
  }

  final AudioPlayer _player;
  final _playingCtrl = StreamController<bool>.broadcast();
  final _bufferingCtrl = StreamController<bool>.broadcast();
  final _positionCtrl = StreamController<Duration>.broadcast();
  final _durationCtrl = StreamController<Duration>.broadcast();
  final _completedCtrl = StreamController<void>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();
  final _skipNextCtrl = StreamController<void>.broadcast();
  final _skipPrevCtrl = StreamController<void>.broadcast();
  final List<StreamSubscription<dynamic>> _subs = [];
  Duration _lastPosition = Duration.zero;
  Duration _lastDuration = Duration.zero;
  bool _lastPlaying = false;

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      session.becomingNoisyEventStream.listen((_) => pause());
    } catch (_) {}
  }

  @override
  Stream<bool> get playingStream => _playingCtrl.stream;
  @override
  Stream<bool> get bufferingStream => _bufferingCtrl.stream;
  @override
  Stream<Duration> get positionStream => _positionCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durationCtrl.stream;
  @override
  Stream<void> get completedStream => _completedCtrl.stream;
  @override
  Stream<String> get errorStream => _errorCtrl.stream;
  @override
  Stream<void> get skipNextRequestStream => _skipNextCtrl.stream;
  @override
  Stream<void> get skipPrevRequestStream => _skipPrevCtrl.stream;
  @override
  Duration get position => _lastPosition;
  @override
  Duration get duration => _lastDuration;
  @override
  bool get isPlaying => _lastPlaying;
  @override
  int? get androidAudioSessionId => _player.androidAudioSessionId;

  @override
  Future<void> loadAndPlay(
    Song track, {
    Duration startAt = Duration.zero,
  }) async {
    try {
      if (track.streamUrl.startsWith('file://')) {
        await _player.setFilePath(
          track.streamUrl.substring(7),
          initialPosition: startAt,
        );
      } else if (track.streamUrl.startsWith('/')) {
        await _player.setFilePath(track.streamUrl, initialPosition: startAt);
      } else {
        await _player.setUrl(
          track.streamUrl,
          headers: track.streamHeaders.isNotEmpty ? track.streamHeaders : null,
          initialPosition: startAt,
        );
      }
      unawaited(
        _player.play().catchError((Object e) {
          if (e is! PlayerInterruptedException && !_errorCtrl.isClosed) {
            _errorCtrl.add(e.toString());
          }
        }),
      );
    } on PlayerInterruptedException {
      // Rapid track switch interrupted loading the previous track; not an error.
    } catch (e) {
      if (!_errorCtrl.isClosed) _errorCtrl.add(e.toString());
    }
  }

  @override
  Future<void> loadOnly(
    Song track, {
    Duration startAt = Duration.zero,
  }) async {
    try {
      if (track.streamUrl.startsWith('file://')) {
        await _player.setFilePath(
          track.streamUrl.substring(7),
          initialPosition: startAt,
        );
      } else if (track.streamUrl.startsWith('/')) {
        await _player.setFilePath(track.streamUrl, initialPosition: startAt);
      } else {
        await _player.setUrl(
          track.streamUrl,
          headers: track.streamHeaders.isNotEmpty ? track.streamHeaders : null,
          initialPosition: startAt,
        );
      }
      await _player.pause();
    } on PlayerInterruptedException {
      // ignored
    } catch (e) {
      if (!_errorCtrl.isClosed) _errorCtrl.add(e.toString());
    }
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _player.dispose();
    await _playingCtrl.close();
    await _bufferingCtrl.close();
    await _positionCtrl.close();
    await _durationCtrl.close();
    await _completedCtrl.close();
    await _errorCtrl.close();
    await _skipNextCtrl.close();
    await _skipPrevCtrl.close();
  }
}

/// Deterministic in-memory AudioEngine for tests & fallback.
class FakeAudioEngine implements AudioEngine {
  final _playingCtrl = StreamController<bool>.broadcast();
  final _bufferingCtrl = StreamController<bool>.broadcast();
  final _positionCtrl = StreamController<Duration>.broadcast();
  final _durationCtrl = StreamController<Duration>.broadcast();
  final _completedCtrl = StreamController<void>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();
  final _skipNextCtrl = StreamController<void>.broadcast();
  final _skipPrevCtrl = StreamController<void>.broadcast();

  Song? lastLoaded;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;

  @override
  Stream<bool> get playingStream => _playingCtrl.stream;
  @override
  Stream<bool> get bufferingStream => _bufferingCtrl.stream;
  @override
  Stream<Duration> get positionStream => _positionCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durationCtrl.stream;
  @override
  Stream<void> get completedStream => _completedCtrl.stream;
  @override
  Stream<String> get errorStream => _errorCtrl.stream;
  @override
  Stream<void> get skipNextRequestStream => _skipNextCtrl.stream;
  @override
  Stream<void> get skipPrevRequestStream => _skipPrevCtrl.stream;

  @override
  Duration get position => _position;
  @override
  Duration get duration => _duration;
  @override
  bool get isPlaying => _playing;

  @override
  int? get androidAudioSessionId => null;

  void emitCompleted() => _completedCtrl.add(null);
  void emitError(String message) => _errorCtrl.add(message);
  void emitSkipNext() => _skipNextCtrl.add(null);
  void emitSkipPrev() => _skipPrevCtrl.add(null);

  void setFakePosition(Duration d) {
    _position = d;
    _positionCtrl.add(d);
  }

  @override
  Future<void> loadAndPlay(
    Song track, {
    Duration startAt = Duration.zero,
  }) async {
    lastLoaded = track;
    _position = startAt;
    _duration = Duration(seconds: track.duration > 0 ? track.duration : 180);
    _playing = true;
    _durationCtrl.add(_duration);
    _positionCtrl.add(_position);
    _playingCtrl.add(true);
    _bufferingCtrl.add(false);
  }

  @override
  Future<void> loadOnly(
    Song track, {
    Duration startAt = Duration.zero,
  }) async {
    lastLoaded = track;
    _position = startAt;
    _duration = Duration(seconds: track.duration > 0 ? track.duration : 180);
    _durationCtrl.add(_duration);
    _positionCtrl.add(_position);
    _bufferingCtrl.add(false);
  }

  @override
  Future<void> play() async {
    _playing = true;
    _playingCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _playingCtrl.add(false);
  }

  @override
  Future<void> stop() async {
    _playing = false;
    _position = Duration.zero;
    _playingCtrl.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    _positionCtrl.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> dispose() async {
    await _playingCtrl.close();
    await _bufferingCtrl.close();
    await _positionCtrl.close();
    await _durationCtrl.close();
    await _completedCtrl.close();
    await _errorCtrl.close();
    await _skipNextCtrl.close();
    await _skipPrevCtrl.close();
  }
}
