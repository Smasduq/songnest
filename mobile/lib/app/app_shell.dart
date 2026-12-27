import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/songnest_theme.dart';
import '../features/account/account_center_screen.dart';
import '../features/diagnostics/diagnostics_screen.dart';
import '../features/discovery/album_detail_screen.dart';
import '../features/discovery/artist_detail_screen.dart';
import '../features/home/home_screen.dart';
import '../features/library/library_screen.dart';
import '../features/liked/liked_screen.dart';
import '../features/lyrics/full_screen_lyrics_screen.dart';
import '../features/lyrics/lyrics_panel.dart';
import '../features/now_playing/mini_player.dart';
import '../features/now_playing/now_playing_sheet.dart';
import '../features/onboarding/app_guide_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/player/player_controller.dart';
import '../features/playlists/add_to_playlist_sheet.dart';
import '../features/playlists/playlist_detail_screen.dart';
import '../features/playlists/spotify_import_sheet.dart';
import '../features/search/search_controller.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_sheet.dart';
import '../features/share/share_card_sheet.dart';
import '../features/updates/app_update_controller.dart';
import '../features/updates/updates_screen.dart';
import '../features/updates/updates_service.dart';
import '../features/widgets/widget_studio_screen.dart';
import '../shared/widgets/glass_container.dart';
import '../shared/widgets/liquid_glass.dart';
import '../shared/widgets/liquid_glass_bottom_nav.dart';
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

  String _titleFor(AppPage page, NavigationState nav) => switch (page) {
        AppPage.home => 'Home',
        AppPage.search => 'Search',
        AppPage.library => 'Your Library',
        AppPage.liked => 'Liked Songs',
        AppPage.playlistDetail =>
            nav.activeCuratedPlaylist?.title ?? 'Playlist',
        AppPage.artistDetail => nav.activeArtist?.name ?? 'Artist',
        AppPage.albumDetail => nav.activeAlbum?.title ?? 'Album',
        AppPage.lyrics => 'Lyrics',
        AppPage.diagnostics => 'Diagnostics',
        AppPage.update => 'App updates',
        AppPage.widgets => 'Home Screen Widgets',
        AppPage.account => 'Account Center',
        AppPage.guide => 'Songnest Guide',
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

    // Automatically prompt user once per session when a newer GitHub Release ships.
    ref.listen<AppUpdateState>(appUpdateProvider, (_, next) {
      if (next.shouldPrompt &&
          !nav.onboardingOpen &&
          !nav.settingsOpen &&
          mounted) {
        ref.read(appUpdateProvider.notifier).markPromptShown();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          showInAppUpdateDialog(
            context,
            release: next.latestRelease!,
            currentVersion: next.currentVersion ?? kFallbackVersion,
            onSkipVersion: () => ref
                .read(appUpdateProvider.notifier)
                .skipVersion(next.latestRelease!.tagName),
            onOpenUpdatesPage: () => navCtrl.go(AppPage.update),
          );
        });
      }
    });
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
    final bottomStackHeight = activeTrack != null ? 124.0 : 62.0;
    final hideFixedHeader = nav.currentPage == AppPage.home ||
        nav.currentPage == AppPage.playlistDetail ||
        nav.currentPage == AppPage.albumDetail ||
        nav.currentPage == AppPage.artistDetail;
    final topInset = hideFixedHeader ? topPad : (topPad + headerHeight + 4);
    final bottomInset = bottomPad + bottomStackHeight + 14;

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

            // Flat authentic Spotify MobileHeader (hidden on Home & full-bleed detail pages)
            if (!hideFixedHeader)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  color: c.background,
                  padding: EdgeInsets.only(
                    top: topPad,
                    left: 14,
                    right: 10,
                  ),
                  child: SizedBox(
                    height: headerHeight,
                    child: nav.currentPage == AppPage.search
                        ? _buildSearchBar(context)
                        : Row(
                            children: [
                              if (nav.currentPage == AppPage.library)
                                GestureDetector(
                                  onTap: () => navCtrl.go(AppPage.account),
                                  child: const SongnestLogoMark(size: 32),
                                )
                              else
                                LiquidGlassIconButton(
                                  onPressed: () => nav.canGoBack
                                      ? navCtrl.back()
                                      : navCtrl.go(AppPage.home),
                                  tooltip: 'Back',
                                  icon: Icons.arrow_back_rounded,
                                  iconSize: 22,
                                  iconColor: c.foreground,
                                ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _titleFor(nav.currentPage, nav),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                    color: c.foreground,
                                  ),
                                ),
                              ),
                              if (nav.currentPage == AppPage.library) ...[
                                LiquidGlassIconButton(
                                  onPressed: () {
                                    navCtrl.go(AppPage.search);
                                    Future.microtask(_searchFocus.requestFocus);
                                  },
                                  tooltip: 'Search',
                                  icon: Icons.search_rounded,
                                  iconSize: 22,
                                  iconColor: c.foreground,
                                ),
                                const SizedBox(width: 6),
                                LiquidGlassIconButton(
                                  onPressed: () => _openCreateSheet(context),
                                  tooltip: 'Create or import',
                                  icon: Icons.add_rounded,
                                  iconSize: 23,
                                  iconColor: c.foreground,
                                ),
                                const SizedBox(width: 6),
                              ],
                              LiquidGlassIconButton(
                                onPressed: navCtrl.openSettings,
                                tooltip: 'Settings',
                                icon: Icons.settings_rounded,
                                iconSize: 21,
                                iconColor: c.mutedForeground,
                              ),
                            ],
                          ),
                  ),
                ),
              ),

            // Floating MiniPlayer + borderless rounded translucent pill Nav (no solid full-width background)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomPad + 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (activeTrack != null)
                      MiniPlayer(
                        onOpen: () => navCtrl.openNowPlaying(),
                      ),
                    if (context.isLiquidGlass)
                      _buildLiquidGlassNav(
                        context: context,
                        current: nav.currentPage,
                        onNavigate: (page) {
                          if (page != AppPage.search) {
                            _searchFocus.unfocus();
                          }
                          navCtrl.go(page);
                        },
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                            child: Container(
                              decoration: BoxDecoration(
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xFF0A0A0D)
                                        .withValues(alpha: 0.72)
                                    : const Color(0xFFF2F2F5)
                                        .withValues(alpha: 0.84),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: c.foreground.withValues(alpha: 0.14),
                                  width: 1.0,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.42),
                                    blurRadius: 20,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: _MobileNav(
                                current: nav.currentPage,
                                onNavigate: (page) {
                                  if (page != AppPage.search) {
                                    _searchFocus.unfocus();
                                  }
                                  navCtrl.go(page);
                                },
                              ),
                            ),
                          ),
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
                  large: false,
                  onColoredSurface: true,
                  edgeFade: true,
                  maxHeight: 288,
                  onShareLines: (lines, activeIdx) => showShareLyricsSheet(
                    context,
                    track: track,
                    lines: lines,
                    initialIndex: activeIdx < 0 ? 0 : activeIdx,
                    seedColor: c.artworkTint,
                  ),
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
                  onOpenDiagnostics: () => navCtrl.go(AppPage.diagnostics),
                  onOpenUpdates: () => navCtrl.go(AppPage.update),
                  onOpenWidgets: () => navCtrl.go(AppPage.widgets),
                  onOpenAccount: () => navCtrl.go(AppPage.account),
                  onOpenGuide: () => navCtrl.go(AppPage.guide),
                  onReplayOnboarding: navCtrl.openOnboarding,
                ),
              ),

            // Replayable Onboarding overlay
            if (nav.onboardingOpen)
              Positioned.fill(
                child: OnboardingScreen(
                  onFinished: navCtrl.closeOnboarding,
                ),
              ),

            // Floating ToastHost
            ToastHost(bottomOffset: activeTrack != null ? 148 : 88),
          ],
        ),
      ),
    );
  }

  static const List<LiquidNavTab> _navTabs = [
    LiquidNavTab(
      id: AppPage.home,
      label: 'Home',
      icon: Icons.home_filled,
      activeIcon: Icons.home_filled,
    ),
    LiquidNavTab(
      id: AppPage.liked,
      label: 'Liked',
      icon: Icons.favorite,
      activeIcon: Icons.favorite,
    ),
    LiquidNavTab(
      id: AppPage.search,
      label: 'Search',
      icon: Icons.search_rounded,
      activeIcon: Icons.search_rounded,
      thickenStroke: true,
    ),
    LiquidNavTab(
      id: AppPage.library,
      label: 'Library',
      icon: Icons.library_music,
      activeIcon: Icons.library_music,
    ),
  ];

  Widget _buildLiquidGlassNav({
    required BuildContext context,
    required AppPage current,
    required ValueChanged<AppPage> onNavigate,
  }) {
    final idx = _navTabs.indexWhere((t) => t.id == current);
    return LiquidGlassBottomNav(
      items: _navTabs,
      currentIndex: idx < 0 ? 0 : idx,
      slidingEnabled: context.liquidGlass.slidingNavBar,
      onSelectIndex: (i) => onNavigate(_navTabs[i].id as AppPage),
    );
  }

  Future<void> _openCreateSheet(BuildContext context) async {
    final c = context.colors;
    final navCtrl = ref.read(navigationProvider.notifier);
    HapticFeedback.selectionClick();

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 14),
                _CreateActionRow(
                  icon: Icons.playlist_add_rounded,
                  title: 'Playlist',
                  subtitle: 'Build a custom offline playlist',
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    final id = await showCreatePlaylistDialog(context, ref);
                    if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
                  },
                ),
                _CreateActionRow(
                  icon: Icons.link_rounded,
                  title: 'Auto-Pull Playlist',
                  subtitle:
                      'YouTube Music, Spotify, Deezer, Apple Music, SoundCloud or CSV',
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    final id = await showSpotifyImportSheet(context, ref);
                    if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
                  },
                ),
                _CreateActionRow(
                  icon: Icons.person_rounded,
                  title: 'Account Center & Backups',
                  subtitle: 'Profile card PNG, .songnest backup & restore seed',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    navCtrl.go(AppPage.account);
                  },
                ),
                _CreateActionRow(
                  icon: Icons.favorite_rounded,
                  title: 'Liked Songs',
                  subtitle: 'Jump straight to your saved favourites',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    navCtrl.go(AppPage.liked);
                  },
                ),
                _CreateActionRow(
                  icon: Icons.widgets_rounded,
                  title: 'Widget Studio',
                  subtitle: 'Customize Android home screen widgets',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    navCtrl.go(AppPage.widgets);
                  },
                ),
                _CreateActionRow(
                  icon: Icons.settings_rounded,
                  title: 'Settings & Diagnostics',
                  subtitle: 'Themes, storage, equalizer & engine',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    navCtrl.openSettings();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    final c = context.colors;
    final searchCtrl = ref.read(searchControllerProvider.notifier);
    final query = ref.watch(searchControllerProvider.select((s) => s.query));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isLiquid = context.isLiquidGlass;
    final barBg = isDark ? const Color(0xFFFFFFFF) : c.foreground;
    final barFg = isLiquid
        ? c.foreground
        : (isDark ? const Color(0xFF121212) : c.background);

    final row = Row(
      children: [
        Icon(
          Icons.search_rounded,
          size: 22,
          color: isLiquid ? c.mutedForeground : barFg,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _searchCtrl,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: barFg,
            ),
            cursorColor: isLiquid ? c.primary : barFg,
            decoration: InputDecoration(
              hintText: 'What do you want to listen to?',
              hintStyle: TextStyle(
                fontWeight: FontWeight.w600,
                color: (isLiquid ? c.mutedForeground : barFg)
                    .withValues(alpha: 0.78),
              ),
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
            icon: Icon(
              Icons.close_rounded,
              size: 22,
              color: barFg,
            ),
          ),
      ],
    );

    if (isLiquid) {
      return Center(
        child: LiquidGlassSurface(
          height: 44,
          borderRadius: BorderRadius.circular(999),
          useBackdropShader: false,
          showShadow: false,
          padding: const EdgeInsets.only(left: 14, right: 6),
          child: row,
        ),
      );
    }

    return Center(
      child: Container(
        height: 44,
        padding: const EdgeInsets.only(left: 12, right: 6),
        decoration: BoxDecoration(
          color: barBg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: row,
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
          onPlaySong: playerCtrl.playSong,
          onPlayTracks: playerCtrl.playTrackList,
          onAddToQueue: playerCtrl.addToQueue,
        );
      case AppPage.playlistDetail:
        final nav = ref.watch(navigationProvider);
        return PlaylistDetailScreen(
          localPlaylistId: nav.activeLocalPlaylistId,
          curatedPlaylist: nav.activeCuratedPlaylist,
          topInset: topInset,
          bottomInset: bottomInset,
          activeTrackId: activeId,
          playing: player.playing,
          resolvingDz: player.resolvingDz,
          onPlayTracks: playerCtrl.playTrackList,
          onPlaySong: playerCtrl.playSong,
          onAddToQueue: playerCtrl.addToQueue,
        );
      case AppPage.artistDetail:
        final nav = ref.watch(navigationProvider);
        if (nav.activeArtist != null) {
          return ArtistDetailScreen(
            artist: nav.activeArtist!,
            topInset: topInset,
            bottomInset: bottomInset,
            activeTrackId: activeId,
            playing: player.playing,
            resolvingDz: player.resolvingDz,
            onPlayTracks: playerCtrl.playTrackList,
            onPlaySong: playerCtrl.playSong,
            onAddToQueue: playerCtrl.addToQueue,
          );
        }
        return HomeScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          activeTrackId: activeId,
          playing: player.playing,
          resolvingDz: player.resolvingDz,
          onPlayHit: (hit) =>
              unawaited(playerCtrl.playDz(hit.dz, hint: hit.toSong())),
          onPlaySong: playerCtrl.playSong,
          onPlayTracks: playerCtrl.playTrackList,
          onAddToQueue: playerCtrl.addToQueue,
        );
      case AppPage.albumDetail:
        final nav = ref.watch(navigationProvider);
        if (nav.activeAlbum != null) {
          return AlbumDetailScreen(
            album: nav.activeAlbum!,
            topInset: topInset,
            bottomInset: bottomInset,
            activeTrackId: activeId,
            playing: player.playing,
            resolvingDz: player.resolvingDz,
            onPlayTracks: playerCtrl.playTrackList,
            onPlaySong: playerCtrl.playSong,
            onAddToQueue: playerCtrl.addToQueue,
          );
        }
        return HomeScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          activeTrackId: activeId,
          playing: player.playing,
          resolvingDz: player.resolvingDz,
          onPlayHit: (hit) =>
              unawaited(playerCtrl.playDz(hit.dz, hint: hit.toSong())),
          onPlaySong: playerCtrl.playSong,
          onPlayTracks: playerCtrl.playTrackList,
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
          onPlayTracks: playerCtrl.playTrackList,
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
        return DiagnosticsScreen(
          topInset: topInset,
          bottomInset: bottomInset,
        );
      case AppPage.update:
        return UpdatesScreen(
          topInset: topInset,
          bottomInset: bottomInset,
        );
      case AppPage.widgets:
        return WidgetStudioScreen(
          topInset: topInset,
          bottomInset: bottomInset,
        );
      case AppPage.account:
        return AccountCenterScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          onOpenGuide: () => ref.read(navigationProvider.notifier).go(AppPage.guide),
          onReplayOnboarding: () =>
              ref.read(navigationProvider.notifier).openOnboarding(),
        );
      case AppPage.guide:
        return AppGuideScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          onReplayOnboarding: () =>
              ref.read(navigationProvider.notifier).openOnboarding(),
          onOpenAccountCenter: () =>
              ref.read(navigationProvider.notifier).go(AppPage.account),
        );
    }
  }
}

class _MobileNav extends StatelessWidget {
  const _MobileNav({
    required this.current,
    required this.onNavigate,
  });

  final AppPage current;
  final ValueChanged<AppPage> onNavigate;

  @override
  Widget build(BuildContext context) {
    const items = [
      (
        page: AppPage.home,
        label: 'Home',
        icon: Icons.home_filled,
        activeIcon: Icons.home_filled,
        thicken: false,
      ),
      (
        page: AppPage.liked,
        label: 'Liked',
        icon: Icons.favorite,
        activeIcon: Icons.favorite,
        thicken: false,
      ),
      (
        page: AppPage.search,
        label: 'Search',
        icon: Icons.search_rounded,
        activeIcon: Icons.search_rounded,
        thicken: true,
      ),
      (
        page: AppPage.library,
        label: 'Library',
        icon: Icons.library_music,
        activeIcon: Icons.library_music,
        thicken: false,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: _NavTabItem(
                icon: current == item.page ? item.activeIcon : item.icon,
                label: item.label,
                active: current == item.page,
                thickenStroke: item.thicken,
                onTap: () => onNavigate(item.page),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavTabItem extends StatelessWidget {
  const _NavTabItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.thickenStroke = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool thickenStroke;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeFg = c.primaryForeground;
    final inactiveFg = isDark ? const Color(0xFFE8E8EC) : const Color(0xFF0A0A0D);
    final iconColor = active ? activeFg : inactiveFg;

    final iconShadows = <Shadow>[
      if (thickenStroke) ...[
        Shadow(color: iconColor, offset: const Offset(0.55, 0)),
        Shadow(color: iconColor, offset: const Offset(-0.55, 0)),
        Shadow(color: iconColor, offset: const Offset(0, 0.55)),
        Shadow(color: iconColor, offset: const Offset(0, -0.55)),
      ],
      if (!active && isDark)
        Shadow(
          color: Colors.black.withValues(alpha: 0.65),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        decoration: BoxDecoration(
          color: active ? c.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 25,
              color: iconColor,
              shadows: iconShadows,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                color: iconColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateActionRow extends StatelessWidget {
  const _CreateActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: c.muted,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 20, color: c.foreground),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          color: c.foreground,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12.5,
          color: c.mutedForeground,
        ),
      ),
    );
  }
}
