import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';

class SearchState {
  const SearchState({
    this.query = '',
    this.hits = const [],
    this.searching = false,
    this.searchFailed = false,
    this.searchError,
    this.autocomplete = const [],
    this.autocompleteLoading = false,
    this.focused = false,
  });

  final String query;
  final List<SearchHit> hits;
  final bool searching;
  final bool searchFailed;
  final String? searchError;
  final List<SearchHit> autocomplete;
  final bool autocompleteLoading;
  final bool focused;

  bool get showSuggestions =>
      focused &&
      query.trim().length >= 2 &&
      (autocompleteLoading || autocomplete.isNotEmpty);

  SearchState copyWith({
    String? query,
    List<SearchHit>? hits,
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
      hits: hits ?? this.hits,
      searching: searching ?? this.searching,
      searchFailed: searchFailed ?? this.searchFailed,
      searchError: clearSearchError ? null : (searchError ?? this.searchError),
      autocomplete: autocomplete ?? this.autocomplete,
      autocompleteLoading: autocompleteLoading ?? this.autocompleteLoading,
      focused: focused ?? this.focused,
    );
  }
}

/// Manages Search & 250ms debounced typeahead autocomplete matching
/// `web/src/components/search-suggest.tsx` and `App.tsx`.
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
    return const SearchState();
  }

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
      searchFailed: false,
      clearSearchError: true,
      autocomplete: const [],
      autocompleteLoading: false,
    );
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
    state = state.copyWith(
      query: override ?? state.query,
      searching: true,
      autocomplete: const [],
      autocompleteLoading: false,
      focused: false,
    );
    try {
      final hits = await ref.read(musicApiProvider).searchSongs(q);
      if (_disposed || gen != _searchGen) return;
      state = state.copyWith(
        hits: hits,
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
