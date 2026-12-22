import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';

enum SearchTab { songs, albums, artists, playlists }

class SearchState {
  const SearchState({
    this.query = '',
    this.tab = SearchTab.songs,
    this.hits = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
    this.history = const [],
    this.searching = false,
    this.searchFailed = false,
    this.searchError,
    this.autocomplete = const [],
    this.autocompleteLoading = false,
    this.focused = false,
  });

  final String query;
  final SearchTab tab;
  final List<SearchHit> hits;
  final List<AlbumSummary> albums;
  final List<ArtistSummary> artists;
  final List<CuratedPlaylist> playlists;
  final List<String> history;
  final bool searching;
  final bool searchFailed;
  final String? searchError;
  final List<SearchHit> autocomplete;
  final bool autocompleteLoading;
  final bool focused;

  bool get hasAnyResults =>
      hits.isNotEmpty ||
      albums.isNotEmpty ||
      artists.isNotEmpty ||
      playlists.isNotEmpty;

  bool get showSuggestions =>
      focused &&
      query.trim().length >= 2 &&
      (autocompleteLoading || autocomplete.isNotEmpty);

  SearchState copyWith({
    String? query,
    SearchTab? tab,
    List<SearchHit>? hits,
    List<AlbumSummary>? albums,
    List<ArtistSummary>? artists,
    List<CuratedPlaylist>? playlists,
    List<String>? history,
    bool? searching,
    bool? searchFailed,
    String? searchError,
    bool clearSearchError = false,
    List<SearchHit>? autocomplete,
    bool? autocompleteLoading,
    bool? focused,
  }) {
    return SearchState(
      query: query ?? this.query,
      tab: tab ?? this.tab,
      hits: hits ?? this.hits,
      albums: albums ?? this.albums,
      artists: artists ?? this.artists,
      playlists: playlists ?? this.playlists,
      history: history ?? this.history,
      searching: searching ?? this.searching,
      searchFailed: searchFailed ?? this.searchFailed,
      searchError: clearSearchError ? null : (searchError ?? this.searchError),
      autocomplete: autocomplete ?? this.autocomplete,
      autocompleteLoading: autocompleteLoading ?? this.autocompleteLoading,
      focused: focused ?? this.focused,
    );
  }
}

/// Manages multi-tab Search (Songs, Albums, Artists, Playlists), persistent
/// recent search history, and 250ms debounced typeahead autocomplete.
class SearchController extends Notifier<SearchState> {
  Timer? _debounce;
  int _autoGen = 0;
  int _searchGen = 0;
  bool _disposed = false;

  Duration debounceDuration = const Duration(milliseconds: 250);

  @override
  SearchState build() {
    ref.onDispose(() {
      _disposed = true;
      _debounce?.cancel();
    });
    final history = ref.read(prefsStoreProvider).getSearchHistory();
    return SearchState(history: history);
  }

  void setTab(SearchTab tab) => state = state.copyWith(tab: tab);

  void setFocused(bool focused) {
    if (state.focused == focused) return;
    state = state.copyWith(focused: focused);
    if (focused && state.query.trim().length >= 2) {
      _scheduleAutocomplete(state.query);
    } else if (!focused) {
      _debounce?.cancel();
      _autoGen++;
      state = state.copyWith(autocomplete: const [], autocompleteLoading: false);
    }
  }

  void setQuery(String q) {
    state = state.copyWith(query: q);
    if (state.focused) {
      _scheduleAutocomplete(q);
    }
  }

  void clear() {
    _debounce?.cancel();
    _autoGen++;
    state = state.copyWith(
      query: '',
      hits: const [],
      albums: const [],
      artists: const [],
      playlists: const [],
      searchFailed: false,
      clearSearchError: true,
      autocomplete: const [],
      autocompleteLoading: false,
    );
  }

  Future<void> removeHistory(String query) async {
    await ref.read(prefsStoreProvider).removeSearchHistory(query);
    if (_disposed) return;
    state = state.copyWith(
      history: ref.read(prefsStoreProvider).getSearchHistory(),
    );
  }

  Future<void> clearHistory() async {
    await ref.read(prefsStoreProvider).clearSearchHistory();
    if (_disposed) return;
    state = state.copyWith(history: const []);
  }

  void _scheduleAutocomplete(String raw) {
    _debounce?.cancel();
    final trimmed = raw.trim();
    if (trimmed.length < 2) {
      _autoGen++;
      state = state.copyWith(autocomplete: const [], autocompleteLoading: false);
      return;
    }
    final gen = ++_autoGen;
    state = state.copyWith(autocompleteLoading: true);
    _debounce = Timer(debounceDuration, () async {
      try {
        final hits = await ref.read(musicApiProvider).fetchAutocomplete(trimmed);
        if (_disposed || gen != _autoGen) return;
        state = state.copyWith(autocomplete: hits, autocompleteLoading: false);
      } catch (_) {
        if (_disposed || gen != _autoGen) return;
        state = state.copyWith(autocomplete: const [], autocompleteLoading: false);
      }
    });
  }

  Future<void> runSearch([String? override]) async {
    final q = (override ?? state.query).trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    _autoGen++;
    final gen = ++_searchGen;

    await ref.read(prefsStoreProvider).addSearchHistory(q);
    if (_disposed || gen != _searchGen) return;

    state = state.copyWith(
      query: override ?? state.query,
      history: ref.read(prefsStoreProvider).getSearchHistory(),
      searching: true,
      autocomplete: const [],
      autocompleteLoading: false,
      focused: false,
    );

    try {
      final deezer = ref.read(deezerClientProvider);
      final songsFuture = ref.read(musicApiProvider).searchSongs(q);
      final albumsFuture =
          deezer.searchAlbums(q).catchError((_) => const <AlbumSummary>[]);
      final artistsFuture =
          deezer.searchArtists(q).catchError((_) => const <ArtistSummary>[]);
      final playlistsFuture =
          deezer.searchPlaylists(q).catchError((_) => const <CuratedPlaylist>[]);

      final results = await Future.wait([
        songsFuture,
        albumsFuture,
        artistsFuture,
        playlistsFuture,
      ]);
      if (_disposed || gen != _searchGen) return;
      state = state.copyWith(
        hits: results[0] as List<SearchHit>,
        albums: results[1] as List<AlbumSummary>,
        artists: results[2] as List<ArtistSummary>,
        playlists: results[3] as List<CuratedPlaylist>,
        searching: false,
        searchFailed: false,
        clearSearchError: true,
      );
    } catch (e) {
      if (_disposed || gen != _searchGen) return;
      final customUrl = ref.read(backendModeProvider) == BackendMode.customServer
          ? ref.read(prefsStoreProvider).getMusicServerUrl()
          : null;
      state = state.copyWith(
        hits: const [],
        albums: const [],
        artists: const [],
        playlists: const [],
        searching: false,
        searchFailed: true,
        searchError: friendlyNetworkError(e, customServerUrl: customUrl),
      );
    }
  }

  Future<void> pickSuggestion(SearchHit hit) async {
    final label = '${hit.title} ${hit.artist}';
    await runSearch(label);
  }
}

final searchControllerProvider =
    NotifierProvider<SearchController, SearchState>(
  SearchController.new,
);
