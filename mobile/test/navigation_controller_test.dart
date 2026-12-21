import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songnest_mobile/app/navigation_controller.dart';

void main() {
  test('navigation stack avoids consecutive duplicates and pops in order', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final ctrl = container.read(navigationProvider.notifier);
    expect(container.read(navigationProvider).currentPage, AppPage.home);

    ctrl.go(AppPage.home);
    expect(container.read(navigationProvider).history, [AppPage.home]);

    ctrl.go(AppPage.search);
    ctrl.go(AppPage.library);
    expect(
      container.read(navigationProvider).history,
      [AppPage.home, AppPage.search, AppPage.library],
    );

    ctrl.back();
    expect(container.read(navigationProvider).currentPage, AppPage.search);
  });

  test('handleBackPress follows exact Android priority chain', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final ctrl = container.read(navigationProvider.notifier);
    ctrl.go(AppPage.liked);
    ctrl.openAuth();
    ctrl.openNowPlaying(full: true);
    ctrl.openFullScreenLyrics();
    ctrl.openSettings();

    // 1. Settings closes first
    expect(ctrl.handleBackPress(), isTrue);
    expect(container.read(navigationProvider).settingsOpen, isFalse);

    // 2. Full-screen lyrics closes next
    expect(ctrl.handleBackPress(), isTrue);
    expect(container.read(navigationProvider).fullScreenLyricsOpen, isFalse);

    // 3. Now Playing steps down from fullscreen -> normal
    expect(ctrl.handleBackPress(), isTrue);
    expect(container.read(navigationProvider).nowPlayingFull, isFalse);
    expect(container.read(navigationProvider).nowPlayingOpen, isTrue);

    // 4. Now Playing normal closes
    expect(ctrl.handleBackPress(), isTrue);
    expect(container.read(navigationProvider).nowPlayingOpen, isFalse);

    // 5. Auth closes
    expect(ctrl.handleBackPress(), isTrue);
    expect(container.read(navigationProvider).authOpen, isFalse);

    // 6. Page history pops back to Home
    expect(ctrl.handleBackPress(), isTrue);
    expect(container.read(navigationProvider).currentPage, AppPage.home);

    // 7. At root -> returns false so OS can exit
    expect(ctrl.handleBackPress(), isFalse);
  });
}
