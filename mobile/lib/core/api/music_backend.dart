import '../models/music_models.dart';

/// Common backend interface shared by the standalone on-device Dart engine
/// (`LocalMusicBackend`) and the remote HTTP client (`MusicApiClient`).
abstract class MusicBackend {
  Future<HealthStatus> fetchHealth();
  Future<List<Song>> fetchLibrary();
  Future<void> deleteTrack(int dbId);
  Future<List<SearchHit>> searchSongs(String query);
  Future<List<SearchHit>> fetchAutocomplete(String query);
  Future<List<SearchHit>> fetchSuggestions();
  Future<Song> resolveTrack(int dz, {bool fresh = false});
  Future<List<LikedRow>> fetchLikedRows();
  Future<void> setLiked(Song song, bool liked);
  Future<({int tracksUpdated, int likesUpdated})> refreshArtists();
  Future<int> enqueueDownload(int dz);
  Future<List<DownloadJob>> fetchDownloadJobs();
  Future<LyricsResponse> fetchLyrics(Song song, {bool fresh = false});
  Future<int> setLyricOffset(String key, int offsetMs);
  Future<DownloaderStatus> fetchDownloader();
  Future<DownloaderStatus> postDownloaderUpdate();
  Future<DownloaderStatus> postDownloaderRecheck();
  Future<DownloaderStatus> postDownloaderRuntime(String setting);
  Future<bool> fetchCookiesStatus();
  Future<void> postCookies(String content);
}

/// Converts raw Dart/OS socket errors into clean user-facing copy — never
/// leaks ephemeral client socket ports (`port = 47832`) or `errno = 111`.
String friendlyNetworkError(Object error, {String? customServerUrl}) {
  final raw = error.toString();
  final lower = raw.toLowerCase();

  if (lower.contains('connection refused') ||
      lower.contains('errno = 111') ||
      lower.contains('failed host lookup') ||
      lower.contains('network is unreachable') ||
      lower.contains('socketexception') ||
      lower.contains('clientexception')) {
    if (customServerUrl != null && customServerUrl.isNotEmpty) {
      return "Couldn't reach the server at $customServerUrl. Check that it's running or switch to On-Device mode in Settings.";
    }
    return "Couldn't connect to the music catalog. Check your internet connection and tap Retry.";
  }

  if (lower.contains('timed out') || lower.contains('timeoutexception')) {
    return 'The connection timed out — check your internet and try again.';
  }

  return raw
      .replaceFirst(RegExp(r'^Exception:\s*'), '')
      .replaceFirst(RegExp(r'^MusicApiException:\s*'), '');
}
