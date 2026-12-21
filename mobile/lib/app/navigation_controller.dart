import 'package:flutter_riverpod/flutter_riverpod.dart';

/// All Songnest Android pages (no auth/profile routes).
enum AppPage {
  home,
  search,
  library,
  liked,
  lyrics,
  diagnostics,
  update,
}

class NavigationState {
  const NavigationState({
    this.history = const [AppPage.home],
    this.settingsOpen = false,
    this.nowPlayingOpen = false,
    this.nowPlayingFull = false,
    this.fullScreenLyricsOpen = false,
  });

  final List<AppPage> history;
  final bool settingsOpen;
  final bool nowPlayingOpen;
  final bool nowPlayingFull;
  final bool fullScreenLyricsOpen;

  AppPage get currentPage => history.isEmpty ? AppPage.home : history.last;
  bool get canGoBack => history.length > 1;

  NavigationState copyWith({
    List<AppPage>? history,
    bool? settingsOpen,
    bool? nowPlayingOpen,
    bool? nowPlayingFull,
    bool? fullScreenLyricsOpen,
  }) {
    return NavigationState(
      history: history ?? this.history,
      settingsOpen: settingsOpen ?? this.settingsOpen,
      nowPlayingOpen: nowPlayingOpen ?? this.nowPlayingOpen,
      nowPlayingFull: nowPlayingFull ?? this.nowPlayingFull,
      fullScreenLyricsOpen: fullScreenLyricsOpen ?? this.fullScreenLyricsOpen,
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
