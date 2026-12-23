import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/api/music_api_client.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../shared/widgets/song_card.dart';

class DownloadProgressEntry {
  const DownloadProgressEntry({
    required this.state,
    required this.progress,
  });

  final DlState state;
  final int progress;

  static const DownloadProgressEntry idle = DownloadProgressEntry(
    state: DlState.idle,
    progress: 0,
  );
}

/// Frontend download gate matching `web/src/App.tsx`:
/// - Max 2 concurrent downloads
/// - ~2s spacing between starts (shows `queued` while waiting)
/// - 5-minute pause after rate-limit/bot-check errors
/// - `AlreadyInLibraryException` treated as success
class DownloadQueueController
    extends Notifier<Map<String, DownloadProgressEntry>> {
  static const int maxConcurrent = 2;

  int _active = 0;
  DateTime _lastStart = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;

  /// Configurable timing hooks for fast unit tests.
  Duration spacing = const Duration(seconds: 2);
  Duration pollInterval = const Duration(milliseconds: 400);
  Duration cooldownDuration = const Duration(minutes: 5);
  Duration jobTimeout = const Duration(minutes: 10);

  @override
  Map<String, DownloadProgressEntry> build() {
    ref.onDispose(() => _disposed = true);
    return const {};
  }

  DownloadProgressEntry entryFor(String mapKey) =>
      state[mapKey] ?? DownloadProgressEntry.idle;

  void _setEntry(String mapKey, DlState dlState, int progress) {
    if (_disposed) return;
    state = {
      ...state,
      mapKey: DownloadProgressEntry(state: dlState, progress: progress),
    };
  }

  static final _rateLimitPattern = RegExp(
    r'429|throttl|rate.?limit|sign.?in|bot',
    caseSensitive: false,
  );
  static final _extractorPattern = RegExp(
    r'extract|unsupported url|ejs|js runtime|challenge',
    caseSensitive: false,
  );

  Future<void> downloadSong(
    int dz,
    String mapKey, {
    required Future<void> Function(int dz) onDownloaded,
  }) async {
    final toast = ref.read(toastProvider.notifier);
    final now = DateTime.now();
    if (now.isBefore(_cooldownUntil)) {
      final secs =
          (_cooldownUntil.difference(now).inMilliseconds / 1000).ceil();
      toast.show('Downloads paused (rate limited) — retry in ${secs}s');
      return;
    }

    _setEntry(mapKey, DlState.working, 0);
    toast.show('Downloading…');

    var queuedShown = false;
    while (!_disposed) {
      if (_active < maxConcurrent) {
        final elapsed = DateTime.now().difference(_lastStart);
        if (elapsed >= spacing) break;
        if (!queuedShown) {
          queuedShown = true;
          _setEntry(mapKey, DlState.queued, 0);
        }
        final remaining = spacing - elapsed;
        await Future<void>.delayed(
          remaining < const Duration(milliseconds: 500)
              ? remaining
              : const Duration(milliseconds: 500),
        );
        continue;
      }
      if (!queuedShown) {
        queuedShown = true;
        _setEntry(mapKey, DlState.queued, 0);
      }
      await Future<void>.delayed(
        spacing < const Duration(milliseconds: 500)
            ? spacing
            : const Duration(milliseconds: 500),
      );
    }
    if (_disposed) return;

    if (queuedShown) {
      _setEntry(mapKey, DlState.working, 0);
    }

    _active++;
    _lastStart = DateTime.now();
    try {
      final api = ref.read(musicApiProvider);
      final jobId = await api.enqueueDownload(dz);
      await _waitForDownload(api, jobId, dz, (pct) {
        _setEntry(mapKey, DlState.working, pct);
      });
      _setEntry(mapKey, DlState.done, 100);
      toast.show('Downloaded');
      await onDownloaded(dz);
    } on AlreadyInLibraryException {
      _setEntry(mapKey, DlState.done, 100);
      toast.show('Downloaded');
      await onDownloaded(dz);
    } catch (e) {
      final msg = e.toString();
      final lower = msg.toLowerCase();
      if (_rateLimitPattern.hasMatch(msg)) {
        _cooldownUntil = DateTime.now().add(cooldownDuration);
        toast.show(
          'The source is rate limiting requests. Pausing for a few minutes.',
        );
      } else if (_extractorPattern.hasMatch(msg)) {
        toast.show(
          'Download failed (extractor) — see Settings → Diagnostics',
        );
      } else if (lower.contains('not found') || lower.contains('unplayable')) {
        toast.show('Track unavailable to download right now');
      } else if (lower.contains('403') || lower.contains('forbidden')) {
        toast.show('Download blocked by source — try again shortly');
      } else if (lower.contains('timeout') ||
          lower.contains('socketexception') ||
          lower.contains('failed host lookup')) {
        toast.show(friendlyNetworkError(e));
      } else {
        toast.show('Download failed');
      }
      _setEntry(mapKey, DlState.error, 0);
    } finally {
      _active = (_active - 1).clamp(0, 999);
    }
  }

  Future<void> _waitForDownload(
    MusicBackend api,
    int jobId,
    int dz,
    void Function(int pct) onProgress,
  ) async {
    final start = DateTime.now();
    while (!_disposed) {
      final jobs = await api.fetchDownloadJobs();
      DownloadJob? job;
      for (final j in jobs) {
        if (j.id == jobId) {
          job = j;
          break;
        }
      }
      job ??= jobs.cast<DownloadJob?>().firstWhere(
            (j) =>
                j != null &&
                j.deezerId == dz &&
                (j.status == 'queued' || j.status == 'active'),
            orElse: () => null,
          );
      if (job == null) {
        throw const MusicApiException('job vanished');
      }
      onProgress(job.progress);
      if (job.status == 'done') return;
      if (job.status == 'error') {
        throw MusicApiException(
          job.error.isEmpty ? 'download failed' : job.error,
        );
      }
      if (DateTime.now().difference(start) > jobTimeout) {
        throw const MusicApiException('download timed out');
      }
      await Future<void>.delayed(pollInterval);
    }
  }
}

final downloadQueueProvider = NotifierProvider<DownloadQueueController,
    Map<String, DownloadProgressEntry>>(
  DownloadQueueController.new,
);
