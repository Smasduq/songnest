import 'package:flutter_riverpod/flutter_riverpod.dart';

/// All Songnest SPA pages mirroring `web/src/components/sidebar.tsx`.
enum AppPage {
  home,
  search,
  library,
  liked,
  lyrics,
  diagnostics,
  profile,
  update,
}

class NavigationState {
  const NavigationState({
    this.history = const [AppPage.home],
    this.settingsOpen = false,
    this.nowPlayingOpen = false,
    this.nowPlayingFull = false,
    this.fullScreenLyricsOpen = false,
    this.authOpen = false,
  });

  final List<AppPage> history;
  final bool settingsOpen;
  final bool nowPlayingOpen;
  final bool nowPlayingFull;
  final bool fullScreenLyricsOpen;
  final bool authOpen;

  AppPage get currentPage => history.isEmpty ? AppPage.home : history.last;
  bool get canGoBack => history.length > 1;

  NavigationState copyWith({
    List<AppPage>? history,
    bool? settingsOpen,
    bool? nowPlayingOpen,
    bool? nowPlayingFull,
    bool? fullScreenLyricsOpen,
    bool? authOpen,
  }) {
    return NavigationState(
      history: history ?? this.history,
      settingsOpen: settingsOpen ?? this.settingsOpen,
      nowPlayingOpen: nowPlayingOpen ?? this.nowPlayingOpen,
      nowPlayingFull: nowPlayingFull ?? this.nowPlayingFull,
      fullScreenLyricsOpen: fullScreenLyricsOpen ?? this.fullScreenLyricsOpen,
      authOpen: authOpen ?? this.authOpen,
    );
  }
}

/// Manages page history and overlay sheets with exact Android back-button
/// priority matching `web/src/App.tsx`:
/// Settings -> Full-Screen Lyrics -> Now Playing (full -> normal -> closed)
/// -> Auth -> Page history pop -> Exit app.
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

  void openAuth() => state = state.copyWith(authOpen: true);
  void closeAuth() => state = state.copyWith(authOpen: false);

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
    if (state.authOpen) {
      closeAuth();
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
