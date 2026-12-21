import 'dart:async';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme/songnest_theme.dart';
import '../features/home/home_screen.dart';
import '../features/library/library_screen.dart';
import '../features/liked/liked_screen.dart';
import '../features/lyrics/full_screen_lyrics_screen.dart';
import '../features/lyrics/lyrics_panel.dart';
import '../features/now_playing/mini_player.dart';
import '../features/now_playing/now_playing_sheet.dart';
import '../features/player/player_controller.dart';
import '../features/search/search_controller.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_sheet.dart';
import '../shared/widgets/empty_state.dart';
import '../shared/widgets/glass_container.dart';
import '../shared/widgets/seek_bar.dart';
import 'navigation_controller.dart';
import 'providers.dart';
import 'toast_host.dart';

/// Main mobile shell matching `web/src/App.tsx`:
/// - Frosted `MobileHeader` (with live Search pill on Search tab)
/// - Edge-swipe-back (left 20px)
/// - Animated page transitions
/// - Frosted ambient `#bottom-stack` with blurred album cover glow,
///   `MiniPlayer`, `MobileSeekBar`, and 4-tab `MobileNav`
/// - Draggable 2-detent `NowPlayingSheet`, slide-in `SettingsSheet`, `ToastHost`
/// - `PopScope` Android hardware back priority chain
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  double? _edgeDragStartX;
  double _edgeDragLastX = 0;
  DateTime? _edgeDragStartTime;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() {
      if (!mounted) return;
      ref
          .read(searchControllerProvider.notifier)
          .setFocused(_searchFocus.hasFocus);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onEdgeDragStart(DragStartDetails details) {
    if (details.globalPosition.dx <= 20 &&
        ref.read(navigationProvider).canGoBack) {
      _edgeDragStartX = details.globalPosition.dx;
      _edgeDragLastX = details.globalPosition.dx;
      _edgeDragStartTime = DateTime.now();
    } else {
      _edgeDragStartX = null;
    }
  }

  void _onEdgeDragUpdate(DragUpdateDetails details) {
    if (_edgeDragStartX == null) return;
    _edgeDragLastX = details.globalPosition.dx;
  }

  void _onEdgeDragEnd(DragEndDetails details) {
    final startX = _edgeDragStartX;
    final startTime = _edgeDragStartTime;
    _edgeDragStartX = null;
    _edgeDragStartTime = null;
    if (startX == null || startTime == null) return;
    final width = MediaQuery.sizeOf(context).width;
    final dx = _edgeDragLastX - startX;
    final elapsedMs =
        DateTime.now().difference(startTime).inMilliseconds.clamp(1, 60000);
    final velocityPxPerMs = dx / elapsedMs;
    if (dx > width * 0.4 || velocityPxPerMs > 0.5) {
      ref.read(navigationProvider.notifier).back();
    }
  }

  String _titleFor(AppPage page) => switch (page) {
        AppPage.home => 'Home',
        AppPage.search => 'Search',
        AppPage.library => 'Your Library',
        AppPage.liked => 'Liked Songs',
        AppPage.lyrics => 'Lyrics',
        AppPage.diagnostics => 'Diagnostics',
        AppPage.profile => 'Profile',
        AppPage.update => 'App updates',
      };

  @override
  Widget build(BuildContext context) {
    final nav = ref.watch(navigationProvider);
    final navCtrl = ref.read(navigationProvider.notifier);
    final player = ref.watch(playerProvider);
    final playerCtrl = ref.read(playerProvider.notifier);
    final searchState = ref.watch(searchControllerProvider);
    final health = ref.watch(serverHealthProvider);
    final c = context.colors;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final reduceMotion = context.reduceMotion;

    if (_searchCtrl.text != searchState.query) {
      _searchCtrl.value = TextEditingValue(
        text: searchState.query,
        selection: TextSelection.collapsed(offset: searchState.query.length),
      );
    }

    final activeTrack = player.currentTrack;
    const headerHeight = 56.0;
    final bottomStackHeight = activeTrack != null ? 132.0 : 68.0;
    final topInset = topPad + headerHeight + 12;
    final bottomInset = bottomPad + bottomStackHeight + 16;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final handled = navCtrl.handleBackPress();
        if (!handled) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: c.background,
        body: Stack(
          children: [
            // Main scrollable body with edge-swipe-back
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: _onEdgeDragStart,
                onHorizontalDragUpdate: _onEdgeDragUpdate,
                onHorizontalDragEnd: _onEdgeDragEnd,
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  transitionBuilder: (child, anim) {
                    if (reduceMotion) {
                      return FadeTransition(opacity: anim, child: child);
                    }
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0.04, 0),
                          end: Offset.zero,
                        ).animate(CurvedAnimation(
                          parent: anim,
                          curve: Curves.easeOutCubic,
                        )),
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(nav.currentPage),
                    child: _buildPage(
                      page: nav.currentPage,
                      health: health,
                      player: player,
                      playerCtrl: playerCtrl,
                      topInset: topInset,
                      bottomInset: bottomInset,
                    ),
                  ),
                ),
              ),
            ),

            // Fixed frosted MobileHeader
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: GlassContainer(
                border: Border(
                  bottom: BorderSide(
                    color: c.border.withValues(alpha: 0.25),
                  ),
                ),
                padding: EdgeInsets.only(
                  top: topPad,
                  left: 12,
                  right: 12,
                ),
                child: SizedBox(
                  height: headerHeight,
                  child: nav.currentPage == AppPage.search
                      ? _buildSearchBar(context)
                      : Row(
                          children: [
                            if (nav.currentPage != AppPage.home)
                              IconButton(
                                onPressed: () => navCtrl.go(AppPage.home),
                                tooltip: 'Back',
                                icon: Icon(
                                  LucideIcons.chevronLeft,
                                  color: c.mutedForeground,
                                ),
                              )
                            else
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 4),
                                child: SongnestLogoMark(size: 32),
                              ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _titleFor(nav.currentPage),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                  color: c.foreground,
                                ),
                              ),
                            ),
                            if (nav.currentPage == AppPage.home)
                              IconButton(
                                onPressed: () {
                                  navCtrl.go(AppPage.search);
                                  Future.microtask(_searchFocus.requestFocus);
                                },
                                tooltip: 'Search',
                                icon: Icon(
                                  LucideIcons.search,
                                  size: 20,
                                  color: c.mutedForeground,
                                ),
                              ),
                            IconButton(
                              onPressed: navCtrl.openSettings,
                              tooltip: 'Settings',
                              icon: Icon(
                                LucideIcons.settings,
                                size: 20,
                                color: c.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),

            // Fixed frosted bottom stack (#bottom-stack) with ambient cover glow
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                child: Stack(
                  children: [
                    if (activeTrack != null && activeTrack.coverUrl.isNotEmpty)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ImageFiltered(
                                imageFilter: ImageFilter.blur(
                                  sigmaX: 28,
                                  sigmaY: 28,
                                ),
                                child: Opacity(
                                  opacity: 0.42,
                                  child: CachedNetworkImage(
                                    imageUrl: activeTrack.coverUrl,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.bottomCenter,
                                    end: Alignment.topCenter,
                                    colors: [
                                      c.background.withValues(alpha: 0.78),
                                      c.background.withValues(alpha: 0.38),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    GlassContainer(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                      opacity: activeTrack != null ? 0.58 : 0.74,
                      border: Border(
                        top: BorderSide(
                          color: c.border.withValues(alpha: 0.4),
                        ),
                      ),
                      padding: EdgeInsets.only(bottom: bottomPad),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (activeTrack != null) ...[
                            MiniPlayer(
                              onOpen: () => navCtrl.openNowPlaying(),
                            ),
                            const MobileSeekBar(),
                          ],
                          _MobileNav(
                            current: nav.currentPage,
                            onNavigate: (page) {
                              if (page != AppPage.search) {
                                _searchFocus.unfocus();
                              }
                              navCtrl.go(page);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Draggable NowPlayingSheet overlay
            if (nav.nowPlayingOpen)
              NowPlayingSheet(
                onClose: navCtrl.closeNowPlaying,
                lyricsBuilder: (track) => LyricsPanel(
                  track: track,
                  large: true,
                  edgeFade: false,
                  maxHeight: 288,
                ),
              ),

            // Full-Screen Lyrics overlay
            if (nav.fullScreenLyricsOpen)
              Positioned.fill(
                child: FullScreenLyricsScreen(
                  onClose: navCtrl.closeFullScreenLyrics,
                ),
              ),

            // Slide-in SettingsSheet
            if (nav.settingsOpen)
              Positioned.fill(
                child: SettingsSheet(
                  onClose: navCtrl.closeSettings,
                  onOpenProfile: () => navCtrl.go(AppPage.profile),
                  onOpenDiagnostics: () => navCtrl.go(AppPage.diagnostics),
                  onOpenUpdates: () => navCtrl.go(AppPage.update),
                ),
              ),

            // Floating ToastHost
            ToastHost(bottomOffset: activeTrack != null ? 148 : 88),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    final c = context.colors;
    final searchCtrl = ref.read(searchControllerProvider.notifier);
    final query = ref.watch(searchControllerProvider.select((s) => s.query));

    return Center(
      child: Container(
        height: 42,
        padding: const EdgeInsets.only(left: 14, right: 4),
        decoration: BoxDecoration(
          color: c.card.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.border.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                focusNode: _searchFocus,
                textInputAction: TextInputAction.search,
                style: TextStyle(fontSize: 15, color: c.foreground),
                decoration: InputDecoration(
                  hintText: 'Search artist or song',
                  hintStyle: TextStyle(color: c.mutedForeground),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: searchCtrl.setQuery,
                onSubmitted: (_) {
                  _searchFocus.unfocus();
                  searchCtrl.runSearch();
                },
              ),
            ),
            if (query.isNotEmpty)
              IconButton(
                onPressed: () {
                  _searchCtrl.clear();
                  searchCtrl.clear();
                },
                tooltip: 'Clear search',
                visualDensity: VisualDensity.compact,
                icon: Icon(LucideIcons.x, size: 16, color: c.mutedForeground),
              ),
            SizedBox(
              width: 34,
              height: 34,
              child: FilledButton(
                onPressed: () {
                  _searchFocus.unfocus();
                  searchCtrl.runSearch();
                },
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: c.primaryForeground,
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                ),
                child: const Icon(LucideIcons.search, size: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPage({
    required AppPage page,
    required ServerBootState health,
    required PlayerState player,
    required PlayerController playerCtrl,
    required double topInset,
    required double bottomInset,
  }) {
    final activeId = player.currentTrack?.id;
    switch (page) {
      case AppPage.home:
        return HomeScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          activeTrackId: activeId,
          playing: player.playing,
          resolvingDz: player.resolvingDz,
          onPlayHit: (hit) =>
              unawaited(playerCtrl.playDz(hit.dz, hint: hit.toSong())),
          onAddToQueue: playerCtrl.addToQueue,
        );
      case AppPage.search:
        return SearchScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          activeTrackId: activeId,
          playing: player.playing,
          resolvingDz: player.resolvingDz,
          onPlayHit: (hit) =>
              unawaited(playerCtrl.playDz(hit.dz, hint: hit.toSong())),
          onAddToQueue: playerCtrl.addToQueue,
        );
      case AppPage.library:
        return LibraryScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          activeTrackId: activeId,
          playing: player.playing,
          onPlaySong: playerCtrl.playSong,
          onAddToQueue: playerCtrl.addToQueue,
        );
      case AppPage.liked:
        return LikedScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          activeTrackId: activeId,
          playing: player.playing,
          resolvingDz: player.resolvingDz,
          onPlaySong: playerCtrl.playSong,
          onAddToQueue: playerCtrl.addToQueue,
        );
      case AppPage.lyrics:
        return FullScreenLyricsScreen(
          onClose: () => ref.read(navigationProvider.notifier).back(),
        );
      case AppPage.diagnostics:
        return Padding(
          padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
          child: EmptyState(
            icon: LucideIcons.wrench,
            variant: EmptyStateVariant.inline,
            title: 'Downloader diagnostics',
            body: health.isOnline
                ? 'Backend is connected (${health.health?.backend ?? "ready"}).'
                : 'Backend is currently offline.',
          ),
        );
      case AppPage.profile:
        return Padding(
          padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
          child: const EmptyState(
            icon: LucideIcons.userRound,
            variant: EmptyStateVariant.inline,
            title: 'Make it yours',
            body: 'Sign in to personalize your profile and sync liked songs.',
          ),
        );
      case AppPage.update:
        return Padding(
          padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
          child: const EmptyState(
            icon: LucideIcons.rocket,
            variant: EmptyStateVariant.inline,
            title: 'App updates',
            body: 'This build: 0.4.3',
          ),
        );
    }
  }
}

class _MobileNav extends StatelessWidget {
  const _MobileNav({required this.current, required this.onNavigate});

  final AppPage current;
  final ValueChanged<AppPage> onNavigate;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const items = [
      (page: AppPage.home, label: 'Home', icon: LucideIcons.house),
      (page: AppPage.search, label: 'Search', icon: LucideIcons.search),
      (page: AppPage.library, label: 'Library', icon: LucideIcons.library),
      (page: AppPage.liked, label: 'Liked', icon: LucideIcons.heart),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (final item in items)
            InkWell(
              onTap: () => onNavigate(item.page),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      item.icon,
                      size: 20,
                      color: current == item.page
                          ? c.foreground
                          : c.mutedForeground,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: current == item.page
                            ? c.foreground
                            : c.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
