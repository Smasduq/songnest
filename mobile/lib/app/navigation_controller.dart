import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/music_models.dart';

/// All Songnest Android pages (no auth/profile routes).
enum AppPage {
  home,
  search,
  library,
  liked,
  playlistDetail,
  artistDetail,
  albumDetail,
  lyrics,
  diagnostics,
  update,
  widgets,
}

class NavigationState {
  const NavigationState({
    this.history = const [AppPage.home],
    this.settingsOpen = false,
    this.nowPlayingOpen = false,
    this.nowPlayingFull = false,
    this.fullScreenLyricsOpen = false,
    this.activeLocalPlaylistId,
    this.activeCuratedPlaylist,
    this.activeArtist,
    this.activeAlbum,
  });

  final List<AppPage> history;
  final bool settingsOpen;
  final bool nowPlayingOpen;
  final bool nowPlayingFull;
  final bool fullScreenLyricsOpen;
  final int? activeLocalPlaylistId;
  final CuratedPlaylist? activeCuratedPlaylist;
  final ArtistSummary? activeArtist;
  final AlbumSummary? activeAlbum;

  AppPage get currentPage => history.isEmpty ? AppPage.home : history.last;
  bool get canGoBack => history.length > 1;

  NavigationState copyWith({
    List<AppPage>? history,
    bool? settingsOpen,
    bool? nowPlayingOpen,
    bool? nowPlayingFull,
    bool? fullScreenLyricsOpen,
    int? activeLocalPlaylistId,
    bool clearLocalPlaylist = false,
    CuratedPlaylist? activeCuratedPlaylist,
    bool clearCuratedPlaylist = false,
    ArtistSummary? activeArtist,
    AlbumSummary? activeAlbum,
  }) {
    return NavigationState(
      history: history ?? this.history,
      settingsOpen: settingsOpen ?? this.settingsOpen,
      nowPlayingOpen: nowPlayingOpen ?? this.nowPlayingOpen,
      nowPlayingFull: nowPlayingFull ?? this.nowPlayingFull,
      fullScreenLyricsOpen: fullScreenLyricsOpen ?? this.fullScreenLyricsOpen,
      activeLocalPlaylistId: clearLocalPlaylist
          ? null
          : (activeLocalPlaylistId ?? this.activeLocalPlaylistId),
      activeCuratedPlaylist: clearCuratedPlaylist
          ? null
          : (activeCuratedPlaylist ?? this.activeCuratedPlaylist),
      activeArtist: activeArtist ?? this.activeArtist,
      activeAlbum: activeAlbum ?? this.activeAlbum,
    );
  }
}

/// Manages page history and overlay sheets with Android back-button priority:
/// Settings -> Full-Screen Lyrics -> Now Playing (full -> normal -> closed)
/// -> Page history pop -> Exit app.
class NavigationController extends Notifier<NavigationState> {
  @override
  NavigationState build() => const NavigationState();

  void go(AppPage page) {
    if (state.currentPage == page) return;
    state = state.copyWith(history: [...state.history, page]);
  }

  void openLocalPlaylist(int playlistId) {
    final nextHistory = state.currentPage == AppPage.playlistDetail
        ? state.history
        : [...state.history, AppPage.playlistDetail];
    state = state.copyWith(
      history: nextHistory,
      activeLocalPlaylistId: playlistId,
      clearCuratedPlaylist: true,
    );
  }

  void openCuratedPlaylist(CuratedPlaylist playlist) {
    final nextHistory = state.currentPage == AppPage.playlistDetail
        ? state.history
        : [...state.history, AppPage.playlistDetail];
    state = state.copyWith(
      history: nextHistory,
      activeCuratedPlaylist: playlist,
      clearLocalPlaylist: true,
    );
  }

  void openArtist(ArtistSummary artist) {
    final nextHistory = state.currentPage == AppPage.artistDetail
        ? state.history
        : [...state.history, AppPage.artistDetail];
    state = state.copyWith(history: nextHistory, activeArtist: artist);
  }

  void openAlbum(AlbumSummary album) {
    final nextHistory = state.currentPage == AppPage.albumDetail
        ? state.history
        : [...state.history, AppPage.albumDetail];
    state = state.copyWith(history: nextHistory, activeAlbum: album);
  }

  void back() {
    if (state.history.length <= 1) return;
    state = state.copyWith(
      history: state.history.sublist(0, state.history.length - 1),
    );
  }

  void openSettings() => state = state.copyWith(settingsOpen: true);
  void closeSettings() => state = state.copyWith(settingsOpen: false);

  void openNowPlaying({bool full = false}) =>
      state = state.copyWith(nowPlayingOpen: true, nowPlayingFull: full);

  void setNowPlayingFull(bool full) =>
      state = state.copyWith(nowPlayingFull: full);

  void closeNowPlaying() => state = state.copyWith(
        nowPlayingOpen: false,
        nowPlayingFull: false,
        fullScreenLyricsOpen: false,
      );

  void openFullScreenLyrics() =>
      state = state.copyWith(fullScreenLyricsOpen: true);
  void closeFullScreenLyrics() =>
      state = state.copyWith(fullScreenLyricsOpen: false);

  /// Returns `true` if the back press was consumed in-app; `false` means the
  /// OS may exit/minimize the app.
  bool handleBackPress() {
    if (state.settingsOpen) {
      closeSettings();
      return true;
    }
    if (state.fullScreenLyricsOpen) {
      closeFullScreenLyrics();
      return true;
    }
    if (state.nowPlayingOpen) {
      if (state.nowPlayingFull) {
        setNowPlayingFull(false);
      } else {
        closeNowPlaying();
      }
      return true;
    }
    if (state.canGoBack) {
      back();
      return true;
    }
    return false;
  }
}

final navigationProvider =
    NotifierProvider<NavigationController, NavigationState>(
  NavigationController.new,
);
