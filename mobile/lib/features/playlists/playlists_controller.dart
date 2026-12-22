import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../library/music_data_controller.dart';

class HomeDiscoveryState {
  const HomeDiscoveryState({
    this.userPlaylists = const [],
    this.recentlyPlayed = const [],
    this.featuredPlaylists = const [],
    this.selectedGenre = const GenreChip(
      id: 0,
      label: 'All',
      fallbackQuery: 'top hits',
    ),
    this.genreTracks = const [],
    this.loadingHome = false,
    this.loadingGenre = false,
    this.homeError,
  });

  final List<UserPlaylist> userPlaylists;
  final List<Song> recentlyPlayed;
  final List<CuratedPlaylist> featuredPlaylists;
  final GenreChip selectedGenre;
  final List<SearchHit> genreTracks;
  final bool loadingHome;
  final bool loadingGenre;
  final String? homeError;

  HomeDiscoveryState copyWith({
    List<UserPlaylist>? userPlaylists,
    List<Song>? recentlyPlayed,
    List<CuratedPlaylist>? featuredPlaylists,
    GenreChip? selectedGenre,
    List<SearchHit>? genreTracks,
    bool? loadingHome,
    bool? loadingGenre,
    String? homeError,
    bool clearHomeError = false,
  }) {
    return HomeDiscoveryState(
      userPlaylists: userPlaylists ?? this.userPlaylists,
      recentlyPlayed: recentlyPlayed ?? this.recentlyPlayed,
      featuredPlaylists: featuredPlaylists ?? this.featuredPlaylists,
      selectedGenre: selectedGenre ?? this.selectedGenre,
      genreTracks: genreTracks ?? this.genreTracks,
      loadingHome: loadingHome ?? this.loadingHome,
      loadingGenre: loadingGenre ?? this.loadingGenre,
      homeError: clearHomeError ? null : (homeError ?? this.homeError),
    );
  }
}

/// Manages offline custom playlists, local play history ("Jump back in"),
/// genre filter chips, and curated featured playlists on the Homepage.
class PlaylistsController extends Notifier<HomeDiscoveryState> {
  bool _disposed = false;
  int _genreGen = 0;

  @override
  HomeDiscoveryState build() {
    ref.onDispose(() => _disposed = true);
    Future.microtask(loadInitial);
    return HomeDiscoveryState(selectedGenre: kHomeGenres.first);
  }

  Future<void> loadInitial() async {
    await Future.wait([
      refreshLocalData(),
      refreshDiscovery(state.selectedGenre),
    ]);
  }

  Future<void> refreshLocalData() async {
    try {
      final db = ref.read(localDbProvider);
      final library = ref.read(musicDataProvider).library;
      final results = await Future.wait([
        db.getPlaylists(),
        db.getPlayHistory(limit: 15, library: library),
      ]);
      if (_disposed) return;
      state = state.copyWith(
        userPlaylists: results[0] as List<UserPlaylist>,
        recentlyPlayed: results[1] as List<Song>,
      );
    } catch (_) {
      // Safe fallback in widget tests without sqflite platform channel.
    }
  }

  Future<void> refreshDiscovery(GenreChip genre) async {
    final gen = ++_genreGen;
    state = state.copyWith(
      selectedGenre: genre,
      loadingGenre: true,
      clearHomeError: true,
    );
    try {
      final deezer = ref.read(deezerClientProvider);
      final results = await Future.wait([
        deezer.fetchChartByGenre(
          genre.id,
          fallbackQuery: genre.fallbackQuery,
        ),
        deezer.fetchFeaturedPlaylists(
          genreId: genre.id,
          fallbackQuery: genre.id == 0 ? '' : genre.fallbackQuery,
        ),
      ]);
      if (_disposed || gen != _genreGen) return;
      state = state.copyWith(
        genreTracks: results[0] as List<SearchHit>,
        featuredPlaylists: results[1] as List<CuratedPlaylist>,
        loadingGenre: false,
        clearHomeError: true,
      );
    } catch (e) {
      if (_disposed || gen != _genreGen) return;
      state = state.copyWith(
        loadingGenre: false,
        homeError: friendlyNetworkError(e),
      );
    }
  }

  Future<void> selectGenre(GenreChip genre) async {
    if (genre.id == state.selectedGenre.id && state.genreTracks.isNotEmpty) {
      return;
    }
    await refreshDiscovery(genre);
  }

  Future<int?> createPlaylist(String name, {String description = ''}) async {
    final clean = name.trim();
    if (clean.isEmpty) return null;
    try {
      final id = await ref
          .read(localDbProvider)
          .createPlaylist(clean, description: description);
      await refreshLocalData();
      ref.read(toastProvider.notifier).show('Created playlist “$clean”');
      return id;
    } catch (_) {
      ref.read(toastProvider.notifier).show("Couldn't create playlist");
      return null;
    }
  }

  Future<void> renamePlaylist(int playlistId, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty) return;
    await ref.read(localDbProvider).renamePlaylist(playlistId, clean);
    await refreshLocalData();
    ref.read(toastProvider.notifier).show('Renamed to “$clean”');
  }

  Future<void> deletePlaylist(int playlistId, String name) async {
    await ref.read(localDbProvider).deletePlaylist(playlistId);
    await refreshLocalData();
    ref.read(toastProvider.notifier).show('Deleted “$name”');
  }

  Future<void> addSongToPlaylist(
    int playlistId,
    String playlistName,
    Song song,
  ) async {
    final added =
        await ref.read(localDbProvider).addTrackToPlaylist(playlistId, song);
    await refreshLocalData();
    if (added) {
      ref.read(toastProvider.notifier).show('Added to “$playlistName”');
    } else {
      ref.read(toastProvider.notifier).show('Already in “$playlistName”');
    }
  }

  Future<void> removeSongFromPlaylist(int playlistId, String songId) async {
    await ref
        .read(localDbProvider)
        .removeTrackFromPlaylist(playlistId, songId);
    await refreshLocalData();
  }

  Future<void> reorderPlaylist(
    int playlistId,
    List<String> orderedSongIds,
  ) async {
    await ref
        .read(localDbProvider)
        .reorderPlaylistTracks(playlistId, orderedSongIds);
    await refreshLocalData();
  }

  Future<int?> saveCuratedPlaylist(
    CuratedPlaylist playlist,
    List<Song> tracks,
  ) async {
    final id = await createPlaylist(
      playlist.title,
      description: 'Saved from ${playlist.creator}',
    );
    if (id == null) return null;
    final db = ref.read(localDbProvider);
    for (final song in tracks) {
      await db.addTrackToPlaylist(id, song);
    }
    await refreshLocalData();
    ref
        .read(toastProvider.notifier)
        .show('Saved “${playlist.title}” to Your Playlists');
    return id;
  }

  Future<void> recordPlayed(Song song) async {
    try {
      await ref.read(localDbProvider).recordPlayHistory(song);
      await refreshLocalData();
    } catch (_) {
      // Non-fatal in test environments without SQLite channel.
    }
  }
}

final playlistsProvider =
    NotifierProvider<PlaylistsController, HomeDiscoveryState>(
  PlaylistsController.new,
);
