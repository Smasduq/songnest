import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme/songnest_theme.dart';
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
import '../features/player/player_controller.dart';
import '../features/playlists/playlist_detail_screen.dart';
import '../features/search/search_controller.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_sheet.dart';
import '../features/updates/updates_screen.dart';
import '../features/widgets/widget_studio_screen.dart';
import '../shared/widgets/glass_container.dart';
import '../shared/widgets/playful_motion.dart';
import '../shared/widgets/seek_bar.dart';
import '../shared/widgets/song_artwork.dart';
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
            // Rich ambient theme gradient wash across top of app
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 290,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        c.primary.withValues(alpha: 0.22),
                        c.accent.withValues(alpha: 0.12),
                        c.background.withValues(alpha: 0.0),
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                ),
              ),
            ),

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
                    color: c.border.withValues(alpha: 0.65),
                    width: 1.5,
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
                                onPressed: () => nav.canGoBack
                                    ? navCtrl.back()
                                    : navCtrl.go(AppPage.home),
                                tooltip: 'Back',
                                icon: Icon(
                                  LucideIcons.chevronLeft,
                                  color: c.foreground,
                                ),
                              )
                            else
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 4),
                                child: SongnestLogoMark(size: 34),
                              ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _titleFor(nav.currentPage, nav),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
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
                                  opacity: 0.56,
                                  child: SongArtworkImage(
                                    url: activeTrack.coverUrl,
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
                                      c.background.withValues(alpha: 0.72),
                                      c.background.withValues(alpha: 0.30),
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
                        top: Radius.circular(26),
                      ),
                      opacity: activeTrack != null ? 0.62 : 0.80,
                      border: Border(
                        top: BorderSide(
                          color: activeTrack != null
                              ? c.primary.withValues(alpha: 0.45)
                              : c.border.withValues(alpha: 0.72),
                          width: 1.6,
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
                  onOpenDiagnostics: () => navCtrl.go(AppPage.diagnostics),
                  onOpenUpdates: () => navCtrl.go(AppPage.update),
                  onOpenWidgets: () => navCtrl.go(AppPage.widgets),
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
    }
  }
}

class _MobileNav extends StatelessWidget {
  const _MobileNav({required this.current, required this.onNavigate});

  final AppPage current;
  final ValueChanged<AppPage> onNavigate;

  @override
  Widget build(BuildContext context) {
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
            _NavTabItem(
              icon: item.icon,
              label: item.label,
              active: current == item.page,
              onTap: () => onNavigate(item.page),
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
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final playful = context.playfulMotion;
    return BouncyTap(
      onTap: onTap,
      haptic: true,
      child: AnimatedContainer(
        duration: playful
            ? const Duration(milliseconds: 240)
            : Duration.zero,
        curve: Curves.easeOutBack,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
          gradient: active
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    c.primary.withValues(alpha: 0.28),
                    c.accent.withValues(alpha: 0.16),
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(18),
          border: active
              ? Border.all(
                  color: c.primary.withValues(alpha: 0.55),
                  width: 1.5,
                )
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSlide(
              offset: active && playful
                  ? const Offset(0, -0.12)
                  : Offset.zero,
              duration: playful
                  ? const Duration(milliseconds: 260)
                  : Duration.zero,
              curve: Curves.elasticOut,
              child: Icon(
                icon,
                size: 22,
                color: active ? c.primary : c.mutedForeground,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? c.primary : c.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
