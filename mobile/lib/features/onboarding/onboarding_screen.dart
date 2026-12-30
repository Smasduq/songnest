import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/platform/platform_utils.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/glass_container.dart';
import '../account/account_center_screen.dart';
import '../account/user_profile.dart';

/// Editorial Spotify-Noir 4-step Welcome & Onboarding experience:
/// - Story-style segmented top progress bar + live palette ambient glow
/// - Slide 1: Layered soundwave hero + returning-user `.songnest` backup seed
/// - Slide 2: Live interactive theme/font/name mini-player studio preview
/// - Slide 3: Multi-platform playlist auto-pull hub (YT Music, Spotify, Deezer…)
/// - Slide 4: Spotify-style Lyrics + Branded PNG Card + `.songnest` vault showcase
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.onFinished,
  });

  final VoidCallback onFinished;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageCtrl = PageController();
  late final TextEditingController _nameCtrl;
  int _page = 0;
  bool _restoring = false;
  String _liveName = '';

  @override
  void initState() {
    super.initState();
    final existing = ref.read(userProfileProvider);
    final initial = existing.hasCustomName ? existing.displayName : '';
    _liveName = initial;
    _nameCtrl = TextEditingController(text: initial);
    _nameCtrl.addListener(() {
      if (mounted) setState(() => _liveName = _nameCtrl.text.trim());
    });
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    final entered = _nameCtrl.text.trim();
    if (entered.isNotEmpty) {
      final current = ref.read(userProfileProvider);
      await ref
          .read(userProfileProvider.notifier)
          .updateProfile(current.copyWith(displayName: entered));
    }
    await ref.read(onboardingCompletedProvider.notifier).setCompleted(true);
    widget.onFinished();
  }

  Future<void> _restoreBackup() async {
    setState(() => _restoring = true);
    try {
      final restored = await pickAndSeedSongnestBackup(context, ref);
      if (restored && mounted) {
        widget.onFinished();
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  void _next() {
    Haptics.selectionClick();
    if (_page < 3) {
      _pageCtrl.nextPage(
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
    } else {
      _complete();
    }
  }

  void _prev() {
    if (_page <= 0) return;
    Haptics.selectionClick();
    _pageCtrl.previousPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final palette = ref.watch(themePaletteProvider);
    final font = ref.watch(fontFamilyProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: c.background,
      body: Stack(
        children: [
          // Smooth ambient top radial glow tinted by active palette
          Positioned(
            top: -120,
            left: -60,
            right: -60,
            height: 420,
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 420),
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.25),
                    radius: 0.95,
                    colors: [
                      c.primary.withValues(alpha: isDark ? 0.30 : 0.22),
                      c.accent.withValues(alpha: isDark ? 0.12 : 0.08),
                      c.background.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // Story-style 4-segment progress rail
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                  child: Row(
                    children: [
                      for (var i = 0; i < 4; i++)
                        Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 260),
                            margin: EdgeInsets.only(right: i == 3 ? 0 : 6),
                            height: 3.5,
                            decoration: BoxDecoration(
                              color: i <= _page
                                  ? c.primary
                                  : c.foreground.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // Top header: brand mark + step indicator + Skip pill
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 16, 4),
                  child: Row(
                    children: [
                      const SongnestLogoMark(size: 26),
                      const SizedBox(width: 8),
                      Text(
                        '0${_page + 1} / 04',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4,
                          color: c.mutedForeground,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: _complete,
                        style: TextButton.styleFrom(
                          backgroundColor: c.foreground.withValues(alpha: 0.07),
                          foregroundColor: c.mutedForeground,
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Skip',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Main 4-slide PageView
                Expanded(
                  child: PageView(
                    controller: _pageCtrl,
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      _WelcomeHeroSlide(
                        restoring: _restoring,
                        onRestoreBackup: _restoreBackup,
                      ),
                      _PersonalizeSlide(
                        nameCtrl: _nameCtrl,
                        liveName: _liveName,
                        palette: palette,
                        font: font,
                        onSelectPalette: (p) => ref
                            .read(themePaletteProvider.notifier)
                            .setPalette(p),
                        onSelectFont: (f) =>
                            ref.read(fontFamilyProvider.notifier).setFont(f),
                      ),
                      const _PlaylistHubSlide(),
                      const _LyricsAndVaultSlide(),
                    ],
                  ),
                ),

                // Bottom action bar: circular back + full-width pill CTA
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  child: Row(
                    children: [
                      if (_page > 0) ...[
                        Material(
                          color: c.card,
                          shape: CircleBorder(
                            side: BorderSide(
                              color: c.border.withValues(alpha: 0.7),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: IconButton(
                            onPressed: _prev,
                            tooltip: 'Back',
                            constraints: const BoxConstraints(
                              minWidth: 50,
                              minHeight: 50,
                            ),
                            icon: Icon(
                              Icons.arrow_back_rounded,
                              color: c.foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: FilledButton(
                            onPressed: _next,
                            style: FilledButton.styleFrom(
                              backgroundColor: c.primary,
                              foregroundColor: c.primaryForeground,
                              shape: const StadiumBorder(),
                              elevation: 0,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _page == 3 ? 'Start Listening' : 'Continue',
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  _page == 3
                                      ? Icons.play_arrow_rounded
                                      : Icons.arrow_forward_rounded,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Slide 1 — Dramatic layered artwork fan + glowing Songnest medallion + restore card.
class _WelcomeHeroSlide extends StatelessWidget {
  const _WelcomeHeroSlide({
    required this.restoring,
    required this.onRestoreBackup,
  });

  final bool restoring;
  final VoidCallback onRestoreBackup;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 12),
      child: Column(
        children: [
          // Layered tilted visual stage with concentric soundwave rings
          SizedBox(
            height: 224,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Outer pulse ring
                Container(
                  width: 208,
                  height: 208,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: c.primary.withValues(alpha: 0.14),
                      width: 1.2,
                    ),
                  ),
                ),
                // Left tilted mini album card
                Transform.translate(
                  offset: const Offset(-74, 10),
                  child: Transform.rotate(
                    angle: -0.18,
                    child: _MockAlbumTile(
                      colors: const [Color(0xFFE11D48), Color(0xFF4C0519)],
                      icon: Icons.headphones_rounded,
                    ),
                  ),
                ),
                // Right tilted mini album card
                Transform.translate(
                  offset: const Offset(74, 10),
                  child: Transform.rotate(
                    angle: 0.18,
                    child: _MockAlbumTile(
                      colors: const [Color(0xFF4F46E5), Color(0xFF0F172A)],
                      icon: Icons.lyrics_rounded,
                    ),
                  ),
                ),
                // Center glowing Songnest logo medallion
                Container(
                  width: 122,
                  height: 122,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF060608),
                    border: Border.all(
                      color: c.primary.withValues(alpha: 0.65),
                      width: 2.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: c.primary.withValues(alpha: 0.38),
                        blurRadius: 34,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: const SongnestLogoMark(size: 98),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Editorial display headline
          Text(
            'Welcome to Songnest',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 33,
              height: 1.08,
              fontWeight: FontWeight.w900,
              letterSpacing: -1.0,
              color: c.foreground,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Stream & download music offline, sing with live synced lyrics, and keep 100% ownership of your library.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.48,
              color: c.mutedForeground,
            ),
          ),

          const SizedBox(height: 24),

          // Sleek returning-user .songnest backup seed card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.border.withValues(alpha: 0.75)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.restore_rounded,
                        size: 19,
                        color: c.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Returning to Songnest?',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: c.foreground,
                            ),
                          ),
                          Text(
                            'Seed your name, playlists & likes from a .songnest file',
                            style: TextStyle(
                              fontSize: 11.8,
                              color: c.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: restoring ? null : onRestoreBackup,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.primary,
                      side: BorderSide(
                        color: c.primary.withValues(alpha: 0.65),
                        width: 1.4,
                      ),
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                    icon: restoring
                        ? SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.primary,
                            ),
                          )
                        : const Icon(Icons.upload_file_rounded, size: 17),
                    label: const Text(
                      'Restore .songnest Backup',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MockAlbumTile extends StatelessWidget {
  const _MockAlbumTile({required this.colors, required this.icon});

  final List<Color> colors;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 92,
      height: 114,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 32, color: Colors.white.withValues(alpha: 0.9)),
    );
  }
}

/// Slide 2 — Live interactive personalization studio (name + 12 palettes + 7 fonts).
class _PersonalizeSlide extends StatelessWidget {
  const _PersonalizeSlide({
    required this.nameCtrl,
    required this.liveName,
    required this.palette,
    required this.font,
    required this.onSelectPalette,
    required this.onSelectFont,
  });

  final TextEditingController nameCtrl;
  final String liveName;
  final SongnestPalette palette;
  final SongnestFont font;
  final ValueChanged<SongnestPalette> onSelectPalette;
  final ValueChanged<SongnestFont> onSelectFont;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final greeting = liveName.isEmpty ? 'Your Sound Sanctuary' : 'Hey, $liveName';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Make it yours.',
            style: TextStyle(
              fontSize: 30,
              height: 1.08,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.9,
              color: c.foreground,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Preview your name, color palette, and typeface live.',
            style: TextStyle(fontSize: 13.5, color: c.mutedForeground),
          ),
          const SizedBox(height: 14),

          // Live mini Songnest preview card
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  c.primary.withValues(alpha: 0.24),
                  c.card,
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: c.primary.withValues(alpha: 0.5),
                width: 1.3,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: c.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    size: 26,
                    color: c.primaryForeground,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        greeting,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: font.fontFamily,
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: c.foreground,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${palette.label} · ${font.label}',
                        style: TextStyle(
                          fontFamily: font.fontFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: c.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: 20,
                    color: c.primaryForeground,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Display Name',
              hintText: 'What should Songnest call you?',
              prefixIcon: Icon(Icons.person_rounded),
            ),
          ),

          const SizedBox(height: 18),
          Text(
            'COLOR PALETTE (${SongnestPalette.values.length})',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.8,
              color: c.mutedForeground,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: SongnestPalette.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, idx) {
                final p = SongnestPalette.values[idx];
                final active = palette == p;
                return GestureDetector(
                  onTap: () {
                    Haptics.selectionClick();
                    onSelectPalette(p);
                  },
                  child: SizedBox(
                    width: 66,
                    child: Column(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 48,
                          height: 48,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: active ? c.foreground : Colors.transparent,
                              width: 2.2,
                            ),
                          ),
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [p.swatchPrimary, p.swatchAccent],
                              ),
                            ),
                            child: active
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 20,
                                    color: p.swatchPrimary.computeLuminance() >
                                            0.5
                                        ? Colors.black
                                        : Colors.white,
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          p.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight:
                                active ? FontWeight.w800 : FontWeight.w600,
                            color: active ? c.foreground : c.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 14),
          Text(
            'CUSTOM TYPEFACE (${SongnestFont.values.length})',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.8,
              color: c.mutedForeground,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: SongnestFont.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final f = SongnestFont.values[idx];
                final active = font == f;
                return GestureDetector(
                  onTap: () {
                    Haptics.selectionClick();
                    onSelectFont(f);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 88,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: active ? c.primary : c.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: active
                            ? c.primary
                            : c.border.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Aa',
                          style: TextStyle(
                            fontFamily: f.fontFamily,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: active ? c.primaryForeground : c.foreground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          f.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: f.fontFamily,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: active
                                ? c.primaryForeground
                                : c.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Slide 3 — Visual multi-platform playlist auto-pull hub.
class _PlaylistHubSlide extends StatelessWidget {
  const _PlaylistHubSlide();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
      child: Column(
        children: [
          // Connected platform hub visual
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: c.border.withValues(alpha: 0.7)),
            ),
            child: Column(
              children: [
                const Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _PlatformChip('YouTube Music', Color(0xFFFF0033)),
                    _PlatformChip('Spotify', Color(0xFF1ED760)),
                    _PlatformChip('Deezer', Color(0xFFA238FF)),
                    _PlatformChip('Apple Music', Color(0xFFFA243C)),
                    _PlatformChip('SoundCloud', Color(0xFFFF5500)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Column(
                    children: [
                      Container(
                        width: 2,
                        height: 18,
                        color: c.primary.withValues(alpha: 0.65),
                      ),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 22,
                        color: c.primary,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.primary.withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SongnestLogoMark(size: 24),
                      const SizedBox(width: 8),
                      Text(
                        'Auto-Pulled into Songnest',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: c.foreground,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          Text(
            'Every playlist.\nOne sanctuary.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 31,
              height: 1.08,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.9,
              color: c.foreground,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Paste any public playlist link to pull every track automatically, then tap Sync anytime to fetch new additions.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.46,
              color: c.mutedForeground,
            ),
          ),

          const SizedBox(height: 18),
          Row(
            children: [
              _MiniCapabilityCard(
                icon: Icons.bolt_rounded,
                title: 'Up to 5,000',
                subtitle: 'Tracks per playlist',
              ),
              const SizedBox(width: 10),
              _MiniCapabilityCard(
                icon: Icons.sync_rounded,
                title: '1-Tap Sync',
                subtitle: 'Pull fresh updates',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Slide 4 — Spotify-style Lyrics card mockup + Branded PNG & `.songnest` Vault.
class _LyricsAndVaultSlide extends StatelessWidget {
  const _LyricsAndVaultSlide();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 12),
      child: Column(
        children: [
          // Tilted Spotify-style Lyrics + Branded PNG watermark preview
          SizedBox(
            height: 220,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.rotate(
                  angle: -0.04,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2D6659),
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Turn the lights down low',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Feel the rhythm take control',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Every beat feels like home',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.black.withValues(alpha: 0.54),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Row(
                          children: [
                            SongnestLogoMark(size: 20),
                            SizedBox(width: 6),
                            Text(
                              'SONGNEST',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.8,
                                color: Colors.white,
                              ),
                            ),
                            Spacer(),
                            Text(
                              'Shared via Songnest',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                // Floating .songnest vault pill badge
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Transform.rotate(
                    angle: math.pi / 48,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A0A0D),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: c.primary,
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.5),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.verified_rounded,
                            size: 15,
                            color: c.primary,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            '.songnest Backup Ready',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),
          Text(
            'Sing loud.\nShare in style.\nOwn your data.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 30,
              height: 1.08,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.9,
              color: c.foreground,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Export crisp watermarked PNG cards for lyrics, playlists, and your profile — and back up everything offline for any reinstall.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.8,
              height: 1.46,
              color: c.mutedForeground,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _TagPill(icon: Icons.lyrics_rounded, label: '60fps Lyrics'),
              _TagPill(icon: Icons.image_rounded, label: 'PNG Share Cards'),
              _TagPill(icon: Icons.widgets_rounded, label: 'Home Widgets'),
              _TagPill(icon: Icons.backup_rounded, label: 'Offline Vault'),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlatformChip extends StatelessWidget {
  const _PlatformChip(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: c.background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: c.foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniCapabilityCard extends StatelessWidget {
  const _MiniCapabilityCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.border.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 22, color: c.primary),
            const SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: c.foreground,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(fontSize: 12, color: c.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.border.withValues(alpha: 0.65)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: c.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: c.foreground,
            ),
          ),
        ],
      ),
    );
  }
}
