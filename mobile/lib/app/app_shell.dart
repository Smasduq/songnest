import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme/songnest_theme.dart';
import '../features/settings/settings_sheet.dart';
import '../shared/widgets/empty_state.dart';
import '../shared/widgets/glass_container.dart';
import '../shared/widgets/skeleton_card.dart';
import 'navigation_controller.dart';
import 'providers.dart';
import 'toast_host.dart';

/// Main mobile shell matching `web/src/App.tsx`:
/// - Frosted `MobileHeader`
/// - Edge-swipe-back (left 20px)
/// - Animated page view
/// - Frosted ambient `#bottom-stack` with 4-tab `MobileNav`
/// - Slide-in `SettingsSheet` & `ToastHost`
/// - `PopScope` Android hardware back priority chain
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  double? _edgeDragStartX;
  double _edgeDragLastX = 0;
  DateTime? _edgeDragStartTime;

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
    final health = ref.watch(serverHealthProvider);
    final c = context.colors;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final reduceMotion = context.reduceMotion;

    const headerHeight = 56.0;
    const navBarHeight = 64.0;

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
                    if (reduceMotion) return FadeTransition(opacity: anim, child: child);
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
                    child: _PageBody(
                      page: nav.currentPage,
                      health: health,
                      topInset: topPad + headerHeight + 12,
                      bottomInset: bottomPad + navBarHeight + 24,
                      onRetry: () =>
                          ref.read(serverHealthProvider.notifier).boot(),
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
                  child: Row(
                    children: [
                      if (nav.currentPage != AppPage.home &&
                          nav.currentPage != AppPage.search)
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
                          onPressed: () => navCtrl.go(AppPage.search),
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

            // Fixed frosted bottom stack (#bottom-stack)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: GlassContainer(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                border: Border(
                  top: BorderSide(
                    color: c.border.withValues(alpha: 0.4),
                  ),
                ),
                padding: EdgeInsets.only(bottom: bottomPad),
                child: _MobileNav(
                  current: nav.currentPage,
                  onNavigate: navCtrl.go,
                ),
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
            const ToastHost(bottomOffset: 88),
          ],
        ),
      ),
    );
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

/// Placeholder views for Milestone 1 shell — each will be replaced by its
/// full feature screen across Milestones 3–7.
class _PageBody extends StatelessWidget {
  const _PageBody({
    required this.page,
    required this.health,
    required this.topInset,
    required this.bottomInset,
    required this.onRetry,
  });

  final AppPage page;
  final ServerBootState health;
  final double topInset;
  final double bottomInset;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (health.checking && page == AppPage.home) {
      return ListView(
        padding: EdgeInsets.fromLTRB(16, topInset, 16, bottomInset),
        children: const [
          SkeletonCard(),
          SizedBox(height: 12),
          SkeletonCard(),
          SizedBox(height: 12),
          SkeletonCard(),
        ],
      );
    }

    if (!health.isOnline &&
        (page == AppPage.home ||
            page == AppPage.library ||
            page == AppPage.diagnostics)) {
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: OfflineState(
          detail: health.lastError,
          onRetry: onRetry,
        ),
      );
    }

    final (icon, title, body) = switch (page) {
      AppPage.home => (
          LucideIcons.disc3,
          'Nothing suggested yet',
          'New picks appear here once the server responds.',
        ),
      AppPage.search => (
          LucideIcons.searchX,
          'Search for a song or artist',
          'Results land here — try a title, artist, or album.',
        ),
      AppPage.library => (
          LucideIcons.library,
          'Your library is empty',
          'Nothing downloaded yet — search for a song and download it.',
        ),
      AppPage.liked => (
          LucideIcons.heart,
          'Nothing liked yet',
          'Use ⋯ → Like on any song and it lands here.',
        ),
      AppPage.lyrics => (
          LucideIcons.micVocal,
          'No song playing',
          'Pick a song and its lyrics land here.',
        ),
      AppPage.diagnostics => (
          LucideIcons.wrench,
          'Downloader diagnostics',
          'Backend is connected (${health.health?.backend ?? "ready"}).',
        ),
      AppPage.profile => (
          LucideIcons.userRound,
          'Make it yours',
          'Sign in to personalize your profile and sync liked songs.',
        ),
      AppPage.update => (
          LucideIcons.rocket,
          'App updates',
          'This build: 0.4.3',
        ),
    };

    return Padding(
      padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
      child: EmptyState(
        icon: icon,
        variant: EmptyStateVariant.inline,
        title: title,
        body: body,
      ),
    );
  }
}
