import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart' hide RepeatMode, SearchController;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/models/music_models.dart';
import '../core/theme/songnest_theme.dart';
import '../shared/widgets/liquid_glass.dart';
import '../features/discovery/album_detail_screen.dart';
import '../features/discovery/artist_detail_screen.dart';
import '../features/diagnostics/diagnostics_screen.dart';
import '../features/home/home_screen.dart';
import '../features/library/library_screen.dart';
import '../features/library/music_data_controller.dart';
import '../features/liked/liked_screen.dart';
import '../features/lyrics/full_screen_lyrics_screen.dart';
import '../features/onboarding/app_guide_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/player/player_controller.dart';
import '../features/playlists/playlist_detail_screen.dart';
import '../features/search/search_controller.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_sheet.dart';
import '../features/account/account_center_screen.dart';
import '../features/updates/updates_screen.dart';
import '../shared/widgets/marquee.dart';
import '../shared/widgets/seek_bar.dart';
import '../shared/widgets/song_artwork.dart';
import 'navigation_controller.dart';
import 'providers.dart';
import 'toast_host.dart';

const _sidebarWidth = 64.0;
const _playerBarHeight = 96.0;
const _nowPlayingWidth = 300.0;

class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({super.key});

  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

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

  @override
  Widget build(BuildContext context) {
    final nav = ref.watch(navigationProvider);
    final navCtrl = ref.read(navigationProvider.notifier);
    final player = ref.watch(playerProvider);
    final playerCtrl = ref.read(playerProvider.notifier);
    final health = ref.watch(serverHealthProvider);
    final c = context.colors;
    final searchState = ref.watch(searchControllerProvider);

    if (_searchCtrl.text != searchState.query) {
      _searchCtrl.value = TextEditingValue(
        text: searchState.query,
        selection: TextSelection.collapsed(offset: searchState.query.length),
      );
    }

    final activeTrack = player.currentTrack;

    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        final ctrl = HardwareKeyboard.instance.isControlPressed;

        if (key == LogicalKeyboardKey.space) {
          final pf = FocusManager.instance.primaryFocus;
          if (pf != null && pf.context != null &&
              pf.context!.findAncestorWidgetOfExactType<EditableText>() != null) {
            return KeyEventResult.ignored;
          }
          playerCtrl.toggle();
          return KeyEventResult.handled;
        }
        if (ctrl && key == LogicalKeyboardKey.arrowRight) {
          playerCtrl.seekToMs(
            (ref.read(playbackTimeProvider).position +
                    const Duration(seconds: 10))
                .inMilliseconds,
          );
          return KeyEventResult.handled;
        }
        if (ctrl && key == LogicalKeyboardKey.arrowLeft) {
          playerCtrl.seekToMs(
            (ref.read(playbackTimeProvider).position -
                    const Duration(seconds: 10))
                .inMilliseconds,
          );
          return KeyEventResult.handled;
        }
        if (ctrl && key == LogicalKeyboardKey.keyF) {
          navCtrl.go(AppPage.search);
          Future.microtask(_searchFocus.requestFocus);
          return KeyEventResult.handled;
        }
        if (ctrl && key == LogicalKeyboardKey.keyN) {
          playerCtrl.next(manual: true);
          return KeyEventResult.handled;
        }
        if (ctrl && key == LogicalKeyboardKey.keyP) {
          playerCtrl.prev();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
      backgroundColor: c.background,
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    // Left sidebar
                    _DesktopSidebar(
                      currentPage: nav.currentPage,
                      onNavigate: (page) {
                        if (page != AppPage.search) _searchFocus.unfocus();
                        navCtrl.go(page);
                      },
                      onOpenSettings: navCtrl.openSettings,
                    ),

                    // Vertical divider
                    Container(width: 1, color: c.border.withValues(alpha: 0.3)),

                    // Main content
                    Expanded(
                      child: Column(
                        children: [
                          // Desktop header bar
                          _DesktopHeader(
                            nav: nav,
                            navCtrl: navCtrl,
                            searchCtrl: _searchCtrl,
                            searchFocus: _searchFocus,
                          ),
                          // Page content
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 150),
                              transitionBuilder: (child, anim) =>
                                  FadeTransition(opacity: anim, child: child),
                              child: KeyedSubtree(
                                key: ValueKey(nav.currentPage),
                                child: _buildPage(
                                  page: nav.currentPage,
                                  health: health,
                                  player: player,
                                  playerCtrl: playerCtrl,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Right "Now Playing" sidebar
                    if (activeTrack != null) ...[
                      Container(width: 1, color: c.border.withValues(alpha: 0.3)),
                      SizedBox(
                        width: _nowPlayingWidth,
                        child: _NowPlayingSidebar(
                          onOpenLyrics: navCtrl.openFullScreenLyrics,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Bottom player bar
              if (activeTrack != null)
                _DesktopPlayerBar(onOpenLyrics: navCtrl.openFullScreenLyrics),
            ],
          ),

          // Settings overlay (right-side panel)
          if (nav.settingsOpen)
            _DesktopOverlayPanel(
              onClose: navCtrl.closeSettings,
              child: SettingsSheet(
                onClose: navCtrl.closeSettings,
                onOpenDiagnostics: () => navCtrl.go(AppPage.diagnostics),
                onOpenUpdates: () => navCtrl.go(AppPage.update),
                onOpenAccount: () => navCtrl.go(AppPage.account),
                onOpenGuide: () => navCtrl.go(AppPage.guide),
                onReplayOnboarding: navCtrl.openOnboarding,
              ),
            ),

          // Full-screen lyrics overlay
          if (nav.fullScreenLyricsOpen)
            Positioned.fill(
              child: FullScreenLyricsScreen(
                onClose: navCtrl.closeFullScreenLyrics,
              ),
            ),

          // Onboarding overlay
          if (nav.onboardingOpen)
            Positioned.fill(
              child: OnboardingScreen(
                onFinished: navCtrl.closeOnboarding,
              ),
            ),

          // Toasts
          ToastHost(bottomOffset: activeTrack != null ? _playerBarHeight + 16 : 16),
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
  }) {
    final activeId = player.currentTrack?.id;
    const topInset = 0.0;
    final bottomInset = player.currentTrack != null ? 8.0 : 8.0;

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
        // Widget Studio is Android-only; redirect to home on desktop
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
      case AppPage.account:
        return AccountCenterScreen(
          topInset: topInset,
          bottomInset: bottomInset,
          onOpenGuide: () =>
              ref.read(navigationProvider.notifier).go(AppPage.guide),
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

// ---------------------------------------------------------------------------
// Sidebar
// ---------------------------------------------------------------------------

class _DesktopSidebar extends ConsumerWidget {
  const _DesktopSidebar({
    required this.currentPage,
    required this.onNavigate,
    required this.onOpenSettings,
  });

  final AppPage currentPage;
  final ValueChanged<AppPage> onNavigate;
  final VoidCallback onOpenSettings;

  static const _primaryNav = [
    (page: AppPage.home, label: 'Home', icon: Icons.home_rounded, activeIcon: Icons.home_filled),
    (page: AppPage.search, label: 'Search', icon: Icons.search_rounded, activeIcon: Icons.search_rounded),
    (page: AppPage.liked, label: 'Liked Songs', icon: Icons.favorite_border_rounded, activeIcon: Icons.favorite),
    (page: AppPage.library, label: 'Library', icon: Icons.library_music_outlined, activeIcon: Icons.library_music),
  ];

  static const _secondaryNav = [
    (page: AppPage.account, label: 'Account', icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded),
    (page: AppPage.diagnostics, label: 'Diagnostics', icon: LucideIcons.activity, activeIcon: LucideIcons.activity),
    (page: AppPage.guide, label: 'Guide', icon: Icons.menu_book_outlined, activeIcon: Icons.menu_book_rounded),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final isGlass = context.isLiquidGlass;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: _sidebarWidth,
      color: c.background,
      child: Column(
        children: [
          const SizedBox(height: 20),

          // Brand logo
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Image.asset(
              'assets/images/songnest_logo.png',
              width: 32,
              height: 32,
            ),
          ),

          const SizedBox(height: 8),

          // Primary navigation capsule
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _SidebarCapsule(
              isGlass: isGlass,
              isDark: isDark,
              children: [
                for (final item in _primaryNav)
                  _SidebarNavItem(
                    icon: item.icon,
                    activeIcon: item.activeIcon,
                    label: item.label,
                    active: currentPage == item.page,
                    onTap: () => onNavigate(item.page),
                  ),
              ],
            ),
          ),

          const Spacer(),

          // Secondary navigation capsule
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _SidebarCapsule(
              isGlass: isGlass,
              isDark: isDark,
              children: [
                for (final item in _secondaryNav)
                  _SidebarNavItem(
                    icon: item.icon,
                    activeIcon: item.activeIcon,
                    label: item.label,
                    active: currentPage == item.page,
                    onTap: () => onNavigate(item.page),
                  ),
                _SidebarNavItem(
                  icon: Icons.settings_outlined,
                  activeIcon: Icons.settings_rounded,
                  label: 'Settings',
                  active: false,
                  onTap: onOpenSettings,
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _SidebarCapsule extends StatelessWidget {
  const _SidebarCapsule({
    required this.isGlass,
    required this.isDark,
    required this.children,
  });

  final bool isGlass;
  final bool isDark;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );

    if (isGlass) {
      return LiquidGlassSurface(
        borderRadius: BorderRadius.circular(22),
        tintColor: isDark
            ? const Color(0xFF14151B)
            : const Color(0xFFF7F7FA),
        tintOpacity: isDark ? 0.22 : 0.36,
        chromatic: 0.55,
        specular: 1.0,
        useBackdropShader: true,
        showShadow: true,
        child: content,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: c.card.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: c.border.withValues(alpha: 0.2),
        ),
      ),
      child: content,
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;
  OverlayEntry? _labelOverlay;
  final _iconKey = GlobalKey();

  void _showLabel() {
    _removeLabel();
    final renderBox =
        _iconKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    _labelOverlay = OverlayEntry(
      builder: (_) => Positioned(
        left: offset.dx + size.width + 8,
        top: offset.dy + (size.height - 28) / 2,
        child: IgnorePointer(
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF1E1F25)
                    : const Color(0xFFF5F5F8),
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 8,
                    offset: const Offset(2, 2),
                  ),
                ],
              ),
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: c.foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_labelOverlay!);
  }

  void _removeLabel() {
    _labelOverlay?.remove();
    _labelOverlay = null;
  }

  @override
  void dispose() {
    _removeLabel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return MouseRegion(
      onEnter: (_) {
        setState(() => _hovered = true);
        _showLabel();
      },
      onExit: (_) {
        setState(() => _hovered = false);
        _removeLabel();
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          key: _iconKey,
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: widget.active
                ? (isDark
                    ? c.primary.withValues(alpha: 0.18)
                    : c.primary.withValues(alpha: 0.12))
                : _hovered
                    ? c.foreground.withValues(alpha: 0.06)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: widget.active
                ? Border.all(
                    color: c.primary.withValues(alpha: isDark ? 0.4 : 0.3),
                    width: 1,
                  )
                : null,
          ),
          child: Center(
            child: Icon(
              widget.active ? widget.activeIcon : widget.icon,
              size: 22,
              color: widget.active ? c.primary : c.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Desktop header bar (back button, title, search)
// ---------------------------------------------------------------------------

class _DesktopHeader extends ConsumerWidget {
  const _DesktopHeader({
    required this.nav,
    required this.navCtrl,
    required this.searchCtrl,
    required this.searchFocus,
  });

  final NavigationState nav;
  final NavigationController navCtrl;
  final TextEditingController searchCtrl;
  final FocusNode searchFocus;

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
        AppPage.update => 'App Updates',
        AppPage.widgets => 'Widgets',
        AppPage.account => 'Account Center',
        AppPage.guide => 'Songnest Guide',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final searchState = ref.watch(searchControllerProvider);
    final searchNotifier = ref.read(searchControllerProvider.notifier);

    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: c.background,
        border: Border(
          bottom: BorderSide(color: c.border.withValues(alpha: 0.2)),
        ),
      ),
      child: Row(
        children: [
          // Back button
          if (nav.canGoBack)
            IconButton(
              onPressed: navCtrl.back,
              tooltip: 'Back',
              icon: Icon(Icons.arrow_back_rounded, size: 20, color: c.foreground),
            ),
          if (nav.canGoBack) const SizedBox(width: 8),

          // Page title
          Flexible(
            child: Text(
              _titleFor(nav.currentPage, nav),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: c.foreground,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          const Spacer(),

          // Search field (always visible in header)
          Flexible(
            child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: SizedBox(
            height: 36,
            child: _GlassSearchField(
              searchCtrl: searchCtrl,
              searchFocus: searchFocus,
              searchState: searchState,
              searchNotifier: searchNotifier,
              navCtrl: navCtrl,
            ),
          ),
          ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Glass-aware search field
// ---------------------------------------------------------------------------

class _GlassSearchField extends StatelessWidget {
  const _GlassSearchField({
    required this.searchCtrl,
    required this.searchFocus,
    required this.searchState,
    required this.searchNotifier,
    required this.navCtrl,
  });

  final TextEditingController searchCtrl;
  final FocusNode searchFocus;
  final SearchState searchState;
  final SearchController searchNotifier;
  final NavigationController navCtrl;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isGlass = context.isLiquidGlass;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final field = TextField(
      controller: searchCtrl,
      focusNode: searchFocus,
      textInputAction: TextInputAction.search,
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: c.foreground,
      ),
      cursorColor: c.primary,
      decoration: InputDecoration(
        hintText: 'Search songs, artists, albums...',
        hintStyle: TextStyle(
          fontWeight: FontWeight.w500,
          color: c.mutedForeground.withValues(alpha: 0.7),
          fontSize: 13,
        ),
        prefixIcon: Icon(Icons.search_rounded,
            size: 18, color: c.mutedForeground),
        suffixIcon: searchState.query.isNotEmpty
            ? IconButton(
                onPressed: () {
                  searchCtrl.clear();
                  searchNotifier.clear();
                },
                icon: Icon(Icons.close_rounded,
                    size: 16, color: c.mutedForeground),
              )
            : null,
        filled: !isGlass,
        fillColor: isGlass ? Colors.transparent : c.muted.withValues(alpha: 0.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: isGlass
              ? BorderSide.none
              : BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: isGlass
              ? BorderSide.none
              : BorderSide(color: c.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        isDense: true,
      ),
      onChanged: searchNotifier.setQuery,
      onSubmitted: (_) {
        searchFocus.unfocus();
        searchNotifier.runSearch();
        navCtrl.go(AppPage.search);
      },
    );

    if (isGlass) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(18),
          tintColor: isDark
              ? const Color(0xFF14151B)
              : const Color(0xFFF7F7FA),
          tintOpacity: isDark ? 0.18 : 0.30,
          chromatic: 0.4,
          specular: 0.8,
          useBackdropShader: true,
          showShadow: false,
          child: field,
        ),
      );
    }

    return field;
  }
}

// ---------------------------------------------------------------------------
// Desktop player bar
// ---------------------------------------------------------------------------

class _DesktopPlayerBar extends ConsumerWidget {
  const _DesktopPlayerBar({required this.onOpenLyrics});

  final VoidCallback onOpenLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final playerCtrl = ref.read(playerProvider.notifier);
    final time = ref.watch(playbackTimeProvider);
    final c = context.colors;
    final track = player.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final posRatio = time.durationSeconds > 0
        ? (time.positionSeconds / time.durationSeconds).clamp(0.0, 1.0)
        : 0.0;

    final isGlass = context.isLiquidGlass;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final barContent = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          // Left: track info
          SongArtwork(
            url: track.coverUrl,
            width: 44,
            height: 44,
            borderRadius: 8,
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MarqueeText(
                  text: track.title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.foreground,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: c.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Center: controls + seek
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PlayerIconBtn(
                      icon: Icons.shuffle_rounded,
                      size: 16,
                      active: player.shuffle,
                      onPressed: playerCtrl.toggleShuffle,
                      tooltip: 'Shuffle',
                    ),
                    const SizedBox(width: 8),
                    _PlayerIconBtn(
                      icon: Icons.skip_previous_rounded,
                      size: 22,
                      onPressed: playerCtrl.prev,
                      tooltip: 'Previous',
                    ),
                    const SizedBox(width: 4),
                    _PlayPauseBtn(
                      playing: player.playing,
                      buffering: player.buffering,
                      onPressed: playerCtrl.toggle,
                    ),
                    const SizedBox(width: 4),
                    _PlayerIconBtn(
                      icon: Icons.skip_next_rounded,
                      size: 22,
                      onPressed: () => playerCtrl.next(manual: true),
                      tooltip: 'Next',
                    ),
                    const SizedBox(width: 8),
                    _PlayerIconBtn(
                      icon: switch (player.repeat) {
                        RepeatMode.off => Icons.repeat_rounded,
                        RepeatMode.all => Icons.repeat_rounded,
                        RepeatMode.one => Icons.repeat_one_rounded,
                      },
                      size: 16,
                      active: player.repeat != RepeatMode.off,
                      onPressed: playerCtrl.cycleRepeat,
                      tooltip: 'Repeat',
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      _formatDuration(time.position),
                      style: TextStyle(
                        fontSize: 11,
                        color: c.mutedForeground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SongnestSeekBar(
                        value: posRatio,
                        durationSeconds: time.durationSeconds,
                          onSeek: (ratio) {
                            playerCtrl.seekToRatio(ratio);
                          },
                          barHeight: 3,
                          showTimePill: false,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _formatDuration(time.duration),
                        style: TextStyle(
                          fontSize: 11,
                          color: c.mutedForeground,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // Right: lyrics + volume
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PlayerIconBtn(
                icon: LucideIcons.micVocal,
                size: 16,
                onPressed: onOpenLyrics,
                tooltip: 'Lyrics',
              ),
              const SizedBox(width: 8),
              _VolumeControl(),
            ],
          ),
        ],
      ),
    );

    if (isGlass) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: SizedBox(
          height: _playerBarHeight - 14,
          child: LiquidGlassSurface(
            borderRadius: BorderRadius.circular(28),
            tintColor: isDark
                ? const Color(0xFF14151B)
                : const Color(0xFFF7F7FA),
            tintOpacity: isDark ? 0.24 : 0.38,
            chromatic: 0.65,
            specular: 1.15,
            useBackdropShader: true,
            showShadow: true,
            child: barContent,
          ),
        ),
      );
    }

    return SizedBox(
      height: _playerBarHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Ambient blurred cover art background
          if (track.coverUrl.isNotEmpty)
            Positioned.fill(
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform.scale(
                      scale: 1.4,
                      child: Image.network(
                        track.coverUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            c.background.withValues(alpha: 0.7),
                            c.background.withValues(alpha: 0.4),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                    Container(color: c.background.withValues(alpha: 0.55)),
                  ],
                ),
              ),
            ),

          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 1,
            child: Container(color: c.border.withValues(alpha: 0.3)),
          ),

          Positioned.fill(child: barContent),
        ],
      ),
    );
  }

  static String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

// ---------------------------------------------------------------------------
// Player bar sub-widgets
// ---------------------------------------------------------------------------

class _PlayerIconBtn extends StatefulWidget {
  const _PlayerIconBtn({
    required this.icon,
    required this.size,
    required this.onPressed,
    required this.tooltip,
    this.active = false,
  });

  final IconData icon;
  final double size;
  final VoidCallback onPressed;
  final String tooltip;
  final bool active;

  @override
  State<_PlayerIconBtn> createState() => _PlayerIconBtnState();
}

class _PlayerIconBtnState extends State<_PlayerIconBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 400),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: _hovered
                  ? c.foreground.withValues(alpha: 0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              widget.icon,
              size: widget.size,
              color: widget.active ? c.primary : c.foreground,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayPauseBtn extends StatefulWidget {
  const _PlayPauseBtn({
    required this.playing,
    required this.buffering,
    required this.onPressed,
  });

  final bool playing;
  final bool buffering;
  final VoidCallback onPressed;

  @override
  State<_PlayPauseBtn> createState() => _PlayPauseBtnState();
}

class _PlayPauseBtnState extends State<_PlayPauseBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Tooltip(
        message: widget.playing ? 'Pause' : 'Play',
        waitDuration: const Duration(milliseconds: 400),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: _hovered
                  ? c.primary.withValues(alpha: 0.9)
                  : c.primary,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: widget.buffering
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.primaryForeground,
                      ),
                    )
                  : Icon(
                      widget.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 24,
                      color: c.primaryForeground,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VolumeControl extends ConsumerStatefulWidget {
  @override
  ConsumerState<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends ConsumerState<_VolumeControl> {
  double _volume = 1.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final engine = ref.read(audioEngineProvider);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          _volume == 0
              ? Icons.volume_off_rounded
              : _volume < 0.5
                  ? Icons.volume_down_rounded
                  : Icons.volume_up_rounded,
          size: 18,
          color: c.mutedForeground,
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 100,
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              activeTrackColor: c.foreground,
              inactiveTrackColor: c.muted,
              thumbColor: c.foreground,
              overlayColor: c.foreground.withValues(alpha: 0.1),
            ),
            child: Slider(
              value: _volume,
              onChanged: (v) {
                setState(() => _volume = v);
                unawaited(engine.setVolume(v));
              },
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Right sidebar: Now Playing + Queue
// ---------------------------------------------------------------------------

class _NowPlayingSidebar extends ConsumerWidget {
  const _NowPlayingSidebar({required this.onOpenLyrics});

  final VoidCallback onOpenLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final player = ref.watch(playerProvider);
    final playerCtrl = ref.read(playerProvider.notifier);
    final track = player.currentTrack;
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);

    return Container(
      color: c.background,
      child: Column(
        children: [
          // Now Playing header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Text(
                  'Now playing',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    color: c.foreground.withValues(alpha: 0.8),
                  ),
                ),
                const Spacer(),
                _PlayerIconBtn(
                  icon: LucideIcons.micVocal,
                  size: 15,
                  onPressed: onOpenLyrics,
                  tooltip: 'Lyrics',
                ),
              ],
            ),
          ),

          if (track != null) ...[
            // Album art
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SongArtwork(
                    url: track.coverUrl,
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: 14,
                  ),
                ),
              ),
            ),

            // Track info
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MarqueeText(
                    text: track.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  MarqueeText(
                    text: '${track.artist} · ${track.album}',
                    style: TextStyle(
                      fontSize: 12,
                      color: c.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),

            // Like button
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  _NowPlayingActionBtn(
                    icon: data.isLiked(track)
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    label: data.isLiked(track) ? 'Liked' : 'Like',
                    active: data.isLiked(track),
                    onTap: () => dataCtrl.toggleLike(track),
                  ),
                ],
              ),
            ),
          ],

          // Queue header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Row(
              children: [
                Icon(Icons.queue_music_rounded, size: 15, color: c.mutedForeground),
                const SizedBox(width: 6),
                Text(
                  'Up next',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    color: c.mutedForeground,
                  ),
                ),
              ],
            ),
          ),

          Divider(height: 1, color: c.border.withValues(alpha: 0.15)),

          // Queue list
          Expanded(
            child: player.queue.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Queue is empty',
                        style: TextStyle(color: c.mutedForeground, fontSize: 13),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: player.queue.length,
                    itemBuilder: (context, i) {
                      final song = player.queue[i];
                      final isActive = i == player.index;
                      return _QueueRow(
                        song: song,
                        isActive: isActive,
                        onTap: () => playerCtrl.playSong(song),
                        onRemove: isActive
                            ? null
                            : () => playerCtrl.removeFromQueue(song.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _NowPlayingActionBtn extends StatefulWidget {
  const _NowPlayingActionBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  State<_NowPlayingActionBtn> createState() => _NowPlayingActionBtnState();
}

class _NowPlayingActionBtnState extends State<_NowPlayingActionBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: _hovered
                ? c.foreground.withValues(alpha: 0.08)
                : c.muted.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 15,
                color: widget.active ? c.primary : c.foreground,
              ),
              const SizedBox(width: 5),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: widget.active ? c.primary : c.foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueRow extends StatefulWidget {
  const _QueueRow({
    required this.song,
    required this.isActive,
    required this.onTap,
    this.onRemove,
  });

  final Song song;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  State<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends State<_QueueRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          color: widget.isActive
              ? c.primary.withValues(alpha: 0.08)
              : _hovered
                  ? c.foreground.withValues(alpha: 0.04)
                  : Colors.transparent,
          child: Row(
            children: [
              SongArtwork(
                url: widget.song.coverUrl,
                width: 32,
                height: 32,
                borderRadius: 4,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            widget.isActive ? FontWeight.w700 : FontWeight.w500,
                        color: widget.isActive ? c.primary : c.foreground,
                      ),
                    ),
                    Text(
                      widget.song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onRemove != null && _hovered)
                GestureDetector(
                  onTap: widget.onRemove,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded,
                        size: 14, color: c.mutedForeground),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Overlay panel (slides in from right)
// ---------------------------------------------------------------------------

class _DesktopOverlayPanel extends StatelessWidget {
  const _DesktopOverlayPanel({
    required this.onClose,
    required this.child,
  });

  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return Stack(
      children: [
        // Scrim
        Positioned.fill(
          child: GestureDetector(
            onTap: onClose,
            child: Container(
              color: Colors.black.withValues(alpha: 0.3),
            ),
          ),
        ),

        // Panel
        Positioned(
          top: 0,
          right: 0,
          bottom: 0,
          width: 380,
          child: Container(
            decoration: BoxDecoration(
              color: c.background,
              border: Border(
                left: BorderSide(color: c.border.withValues(alpha: 0.3)),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 24,
                  offset: const Offset(-4, 0),
                ),
              ],
            ),
            child: child,
          ),
        ),
      ],
    );
  }
}

