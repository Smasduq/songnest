import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/local/storage_manager.dart';
import '../../core/platform/platform_utils.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/playful_motion.dart';
import '../account/user_profile.dart';
import '../player/player_controller.dart';
import '../updates/app_update_controller.dart';
import '../widgets/home_widget_controller.dart';
import '../widgets/widget_models.dart';

/// Songnest community invite (mirrors `web/src/components/settings-panel.tsx`).
const String kWhatsappCommunityUrl =
    'https://chat.whatsapp.com/COutxvPnS4J3W5vyDSeWxv';

/// Full-screen slide-in Settings sheet: Themes, Downloader diagnostics,
/// App updates, WhatsApp community, and Music server URL override.
class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({
    super.key,
    required this.onClose,
    required this.onOpenDiagnostics,
    required this.onOpenUpdates,
    this.onOpenWidgets,
    this.onOpenAccount,
    this.onOpenGuide,
    this.onReplayOnboarding,
  });

  final VoidCallback onClose;
  final VoidCallback onOpenDiagnostics;
  final VoidCallback onOpenUpdates;
  final VoidCallback? onOpenWidgets;
  final VoidCallback? onOpenAccount;
  final VoidCallback? onOpenGuide;
  final VoidCallback? onReplayOnboarding;

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  late final TextEditingController _musicUrlCtrl;
  StorageBreakdown? _storage;
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(prefsStoreProvider);
    _musicUrlCtrl = TextEditingController(text: prefs.getMusicServerUrl());
    _loadStorage();
  }

  Future<void> _loadStorage() async {
    try {
      final s = await ref.read(storageManagerProvider).inspect();
      if (mounted) setState(() => _storage = s);
    } catch (_) {
      // Safe fallback in unit tests without path_provider platform channel.
    }
  }

  Future<void> _clearCache() async {
    setState(() => _clearingCache = true);
    try {
      final freed = await ref.read(storageManagerProvider).clearTemporaryCache();
      await _loadStorage();
      if (!mounted) return;
      ref.read(toastProvider.notifier).show(
            freed > 0
                ? 'Freed ${StorageManager.formatSize(freed)} of image cache'
                : 'Cache is already clean',
          );
    } finally {
      if (mounted) setState(() => _clearingCache = false);
    }
  }

  @override
  void dispose() {
    _musicUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _openWhatsApp() async {
    final uri = Uri.parse(kWhatsappCommunityUrl);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ref.read(toastProvider.notifier).show("Couldn't open community link");
      }
    } catch (_) {
      if (mounted) {
        ref.read(toastProvider.notifier).show("Couldn't open community link");
      }
    }
  }

  Future<void> _saveUrl() async {
    final prefs = ref.read(prefsStoreProvider);
    await prefs.setMusicServerUrl(_musicUrlCtrl.text);
    if (!mounted) return;
    ref.read(toastProvider.notifier).show('Server URL saved');
    await ref.read(serverHealthProvider.notifier).boot();
  }

  Future<void> _resetUrl() async {
    final prefs = ref.read(prefsStoreProvider);
    await prefs.resetMusicServerUrl();
    if (!mounted) return;
    _musicUrlCtrl.text = kDefaultMusicServerUrl;
    ref.read(toastProvider.notifier).show('Reset to default server');
    await ref.read(serverHealthProvider.notifier).boot();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final themeMode = ref.watch(themeModeProvider);
    final amoledMode = ref.watch(amoledModeProvider);
    final palette = ref.watch(themePaletteProvider);
    final selectedFont = ref.watch(fontFamilyProvider);
    final hideLyricsSync = ref.watch(hideLyricsSyncControlsProvider);
    final lyricsSparkles = ref.watch(lyricsSparklesProvider);
    final lyricsGlassBg = ref.watch(lyricsGlassBackgroundProvider);
    final profile = ref.watch(userProfileProvider);
    final appUpdate = ref.watch(appUpdateProvider);
    final dynamicAccent = ref.watch(dynamicArtworkAccentProvider);
    final playfulMotion = ref.watch(playfulMotionProvider);
    final liquidGlass = ref.watch(liquidGlassConfigProvider);
    final liquidGlassCtrl = ref.read(liquidGlassConfigProvider.notifier);
    final autoplayRadio = ref.watch(autoplayRadioProvider);
    final widgetConfig = ref.watch(homeWidgetConfigProvider);
    final backendMode = ref.watch(backendModeProvider);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Material(
      color: c.background,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.only(
              top: topPad + 8,
              left: 16,
              right: 16,
              bottom: 8,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                LiquidGlassIconButton(
                  onPressed: widget.onClose,
                  tooltip: 'Close settings',
                  icon: LucideIcons.chevronLeft,
                  iconSize: 20,
                  iconColor: c.foreground,
                ),
                Text(
                  'SETTINGS',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 3.0,
                    color: c.mutedForeground,
                  ),
                ),
                const SizedBox(width: 48),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad + 24),
              children: [
                if (widget.onOpenAccount != null) ...[
                  BouncyTap(
                    haptic: true,
                    onTap: () {
                      widget.onOpenAccount!();
                      widget.onClose();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: c.primary.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: profile.avatarColor,
                              shape: BoxShape.circle,
                            ),
                            clipBehavior: Clip.antiAlias,
                            alignment: Alignment.center,
                            child: profile.avatarBytes != null
                                ? Image.memory(
                                    profile.avatarBytes!,
                                    width: 42,
                                    height: 42,
                                    fit: BoxFit.cover,
                                  )
                                : Text(
                                    profile.initials,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.black,
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  profile.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: c.foreground,
                                  ),
                                ),
                                Text(
                                  'Account Center · .songnest Backup & Share Card',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                            color: c.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Row(
                  children: [
                    Icon(
                      LucideIcons.palette,
                      size: 14,
                      color: c.mutedForeground,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'THEMES',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2.2,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: c.subtleFill,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      _ThemeOption(
                        label: 'Light',
                        icon: LucideIcons.sun,
                        selected: themeMode == ThemeMode.light,
                        onTap: () {
                          ref.read(amoledModeProvider.notifier).setEnabled(false);
                          ref
                              .read(themeModeProvider.notifier)
                              .setThemeMode(ThemeMode.light);
                        },
                      ),
                      _ThemeOption(
                        label: 'Dark',
                        icon: LucideIcons.moon,
                        selected: themeMode == ThemeMode.dark && !amoledMode,
                        onTap: () {
                          ref.read(amoledModeProvider.notifier).setEnabled(false);
                          ref
                              .read(themeModeProvider.notifier)
                              .setThemeMode(ThemeMode.dark);
                        },
                      ),
                      _ThemeOption(
                        label: 'AMOLED',
                        icon: LucideIcons.eclipse,
                        selected: themeMode == ThemeMode.dark && amoledMode,
                        onTap: () {
                          ref.read(amoledModeProvider.notifier).setEnabled(true);
                          ref
                              .read(themeModeProvider.notifier)
                              .setThemeMode(ThemeMode.dark);
                        },
                      ),
                      _ThemeOption(
                        label: 'System',
                        icon: LucideIcons.monitor,
                        selected: themeMode == ThemeMode.system,
                        onTap: () => ref
                            .read(themeModeProvider.notifier)
                            .setThemeMode(ThemeMode.system),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'COLOR PALETTE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2.0,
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
                    itemBuilder: (context, idx) {
                      final p = SongnestPalette.values[idx];
                      final selected = palette == p;
                      return BouncyTap(
                        haptic: true,
                        onTap: () => ref
                            .read(themePaletteProvider.notifier)
                            .setPalette(p),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 96,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: selected
                                ? c.primary.withValues(alpha: 0.14)
                                : c.subtleFill,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: selected
                                  ? c.primary
                                  : c.border.withValues(alpha: 0.4),
                              width: selected ? 1.8 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          p.swatchPrimary,
                                          p.swatchAccent,
                                        ],
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: c.border.withValues(alpha: 0.7),
                                        width: 1.0,
                                      ),
                                    ),
                                    child: selected
                                        ? Icon(
                                            LucideIcons.check,
                                            size: 13,
                                            color: p.swatchPrimary
                                                        .computeLuminance() >
                                                    0.5
                                                ? Colors.black
                                                : Colors.white,
                                          )
                                        : null,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 7),
                              Text(
                                p.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selected
                                      ? c.foreground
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
                const SizedBox(height: 14),
                Text(
                  'CUSTOM FONT',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2.0,
                    color: c.mutedForeground,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 62,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: SongnestFont.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final f = SongnestFont.values[idx];
                      final selected = selectedFont == f;
                      return BouncyTap(
                        haptic: true,
                        onTap: () => ref
                            .read(fontFamilyProvider.notifier)
                            .setFont(f),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? c.primary.withValues(alpha: 0.16)
                                : c.subtleFill,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? c.primary
                                  : c.border.withValues(alpha: 0.4),
                              width: selected ? 1.8 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                f.label,
                                style: TextStyle(
                                  fontFamily: f.fontFamily,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: selected
                                      ? c.foreground
                                      : c.mutedForeground,
                                ),
                              ),
                              Text(
                                f.sampleTag,
                                style: TextStyle(
                                  fontFamily: f.fontFamily,
                                  fontSize: 10,
                                  color: c.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(
                      LucideIcons.droplets,
                      size: 14,
                      color: c.mutedForeground,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'INTERFACE STYLE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2.0,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0;
                        i < SongnestSurfaceStyle.values.length;
                        i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(
                        child: _SurfaceStyleCard(
                          style: SongnestSurfaceStyle.values[i],
                          selected:
                              liquidGlass.style == SongnestSurfaceStyle.values[i],
                          onTap: () => liquidGlassCtrl
                              .setStyle(SongnestSurfaceStyle.values[i]),
                        ),
                      ),
                    ],
                  ],
                ),
                AnimatedCrossFade(
                  duration: const Duration(milliseconds: 200),
                  crossFadeState: liquidGlass.isLiquidGlass
                      ? CrossFadeState.showFirst
                      : CrossFadeState.showSecond,
                  secondChild: const SizedBox.shrink(),
                  firstChild: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.subtleFill,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: c.border.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'GLASS CLARITY',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.8,
                              color: c.mutedForeground,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              for (var i = 0;
                                  i < LiquidGlassClarity.values.length;
                                  i++) ...[
                                if (i > 0) const SizedBox(width: 8),
                                Expanded(
                                  child: _GlassChoiceChip(
                                    label: LiquidGlassClarity.values[i].label,
                                    selected: liquidGlass.clarity ==
                                        LiquidGlassClarity.values[i],
                                    onTap: () => liquidGlassCtrl.setClarity(
                                      LiquidGlassClarity.values[i],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Text(
                                'REFRACTION INDEX',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.8,
                                  color: c.mutedForeground,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${(liquidGlass.refraction * 100).round()}%',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: c.primary,
                                ),
                              ),
                            ],
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: c.primary,
                              inactiveTrackColor:
                                  c.border.withValues(alpha: 0.45),
                              thumbColor: c.primary,
                              overlayColor: c.primary.withValues(alpha: 0.18),
                              trackHeight: 4,
                            ),
                            child: Slider(
                              value: liquidGlass.refraction.clamp(0.0, 1.5),
                              min: 0.0,
                              max: 1.5,
                              divisions: 15,
                              onChanged: liquidGlassCtrl.setRefraction,
                            ),
                          ),
                          Row(
                            children: [
                              for (final preset in const [
                                (label: 'Solid', value: 0.0),
                                (label: 'Subtle', value: 0.5),
                                (label: 'Strong', value: 1.0),
                                (label: 'Ultra', value: 1.5),
                              ]) ...[
                                if (preset.label != 'Solid')
                                  const SizedBox(width: 6),
                                Expanded(
                                  child: _GlassChoiceChip(
                                    label: preset.label,
                                    selected: (liquidGlass.refraction -
                                                preset.value)
                                            .abs() <
                                        0.16,
                                    onTap: () => liquidGlassCtrl
                                        .setRefraction(preset.value),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          _SettingsSwitchTile(
                            icon: LucideIcons.sparkles,
                            label: 'GPU optical refraction',
                            subtitle:
                                'Live lens refraction on floating chrome (turn off for Lite Glass)',
                            value: liquidGlass.gpuRefraction,
                            onChanged: liquidGlassCtrl.setGpuRefraction,
                          ),
                          const SizedBox(height: 8),
                          _SettingsSwitchTile(
                            icon: LucideIcons.moveHorizontal,
                            label: 'Slide-to-switch bottom nav',
                            subtitle:
                                'Drag across tabs with a morphing liquid glass lens',
                            value: liquidGlass.slidingNavBar,
                            onChanged: liquidGlassCtrl.setSlidingNavBar,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Icon(
                      Icons.lyrics_rounded,
                      size: 14,
                      color: c.mutedForeground,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'LYRICS',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2.2,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _SettingsSwitchTile(
                  icon: LucideIcons.sparkles,
                  label: 'Sparkles on active lyrics',
                  subtitle:
                      'Animated star sparkles around the current lyric line',
                  value: lyricsSparkles,
                  onChanged: (v) => ref
                      .read(lyricsSparklesProvider.notifier)
                      .setEnabled(v),
                ),
                const SizedBox(height: 8),
                _SettingsSwitchTile(
                  icon: LucideIcons.image,
                  label: 'Glass artwork background',
                  subtitle:
                      'Blurred cover art behind lyrics with frosted glass overlay',
                  value: lyricsGlassBg,
                  onChanged: (v) => ref
                      .read(lyricsGlassBackgroundProvider.notifier)
                      .setEnabled(v),
                ),
                const SizedBox(height: 8),
                _SettingsSwitchTile(
                  icon: Icons.timer_outlined,
                  label: 'Hide timing controls',
                  subtitle:
                      'Hide the ±100ms sync bar for a clean lyrics screen',
                  value: hideLyricsSync,
                  onChanged: (v) => ref
                      .read(hideLyricsSyncControlsProvider.notifier)
                      .setHidden(v),
                ),
                const SizedBox(height: 8),
                _SettingsSwitchTile(
                  icon: LucideIcons.sparkles,
                  label: 'Dynamic artwork accent',
                  subtitle: 'Subtly tint highlights from the playing cover',
                  value: dynamicAccent,
                  onChanged: (v) => ref
                      .read(dynamicArtworkAccentProvider.notifier)
                      .setEnabled(v),
                ),
                const SizedBox(height: 8),
                _SettingsSwitchTile(
                  icon: LucideIcons.smile,
                  label: 'Playful animations',
                  subtitle: 'Bouncy springs, cartoon buddy & note bursts',
                  value: playfulMotion,
                  onChanged: (v) => ref
                      .read(playfulMotionProvider.notifier)
                      .setEnabled(v),
                ),
                const SizedBox(height: 8),
                _SettingsSwitchTile(
                  icon: LucideIcons.radio,
                  label: 'Smart autoplay radio',
                  subtitle: 'Keep playing similar songs when queue ends',
                  value: autoplayRadio,
                  onChanged: (v) => ref
                      .read(autoplayRadioProvider.notifier)
                      .setEnabled(v),
                ),
                if (widget.onOpenGuide != null) ...[
                  const SizedBox(height: 8),
                  _SettingsTile(
                    icon: Icons.menu_book_rounded,
                    label: 'App Guide & Onboarding Tour',
                    onTap: () {
                      widget.onOpenGuide!();
                      widget.onClose();
                    },
                  ),
                ],
                const SizedBox(height: 16),
                if (widget.onOpenWidgets != null) ...[
                  BouncyTap(
                    haptic: true,
                    onTap: () {
                      widget.onOpenWidgets!();
                      widget.onClose();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            c.primary.withValues(alpha: 0.16),
                            c.accent.withValues(alpha: 0.10),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: c.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: c.primary.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              LucideIcons.layoutGrid,
                              size: 19,
                              color: c.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Home Screen Widgets',
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: c.foreground,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.primary,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '4 styles',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: c.primaryForeground,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Bento Deck, wavy progress, pixel fonts & pinning',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                            color: c.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.subtleFill,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons.type,
                              size: 13,
                              color: c.mutedForeground,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'WIDGET FONT',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.8,
                                color: c.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final f in HomeWidgetFontStyle.values)
                              GestureDetector(
                                onTap: () => ref
                                    .read(homeWidgetConfigProvider.notifier)
                                    .setFontStyle(f),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: widgetConfig.fontStyle == f
                                        ? c.primary
                                        : c.card.withValues(alpha: 0.6),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: widgetConfig.fontStyle == f
                                          ? c.primary
                                          : c.border.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Text(
                                    f.label,
                                    style: TextStyle(
                                      fontFamily: f.fontFamily,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: widgetConfig.fontStyle == f
                                          ? c.primaryForeground
                                          : c.mutedForeground,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (isMobile)
                  _SettingsTile(
                    icon: LucideIcons.slidersHorizontal,
                    label: 'System Equalizer & Bass Boost',
                    onTap: () =>
                        ref.read(playerProvider.notifier).openSystemEqualizer(),
                  ),
                if (_storage != null) ...[
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Icon(
                        LucideIcons.hardDrive,
                        size: 14,
                        color: c.mutedForeground,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'STORAGE',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 2.2,
                          color: c.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: c.subtleFill,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      children: [
                        _StorageRow(
                          label:
                              'Offline audio (${_storage!.audioCount} files)',
                          value:
                              StorageManager.formatSize(_storage!.audioBytes),
                        ),
                        const SizedBox(height: 6),
                        _StorageRow(
                          label: 'Saved covers & database',
                          value: StorageManager.formatSize(
                            _storage!.coverBytes + _storage!.databaseBytes,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _StorageRow(
                          label: 'Temporary image cache',
                          value:
                              StorageManager.formatSize(_storage!.cacheBytes),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton(
                            onPressed: _clearingCache ? null : _clearCache,
                            style: OutlinedButton.styleFrom(
                              shape: const StadiumBorder(),
                              side: BorderSide(
                                color: c.border.withValues(alpha: 0.7),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            child: Text(
                              _clearingCache
                                  ? 'Clearing…'
                                  : 'Clear image cache',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: c.foreground,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                _SettingsTile(
                  icon: LucideIcons.wrench,
                  label: 'Downloader diagnostics',
                  onTap: () {
                    widget.onOpenDiagnostics();
                    widget.onClose();
                  },
                ),
                const SizedBox(height: 10),
                _SettingsTile(
                  icon: LucideIcons.arrowDownToLine,
                  label: appUpdate.hasUpdate && appUpdate.latestRelease != null
                      ? 'App updates · ${appUpdate.latestRelease!.tagName} available'
                      : 'App updates',
                  badgeText: appUpdate.hasUpdate ? 'NEW' : null,
                  onTap: () {
                    widget.onOpenUpdates();
                    widget.onClose();
                  },
                ),
                const SizedBox(height: 10),
                _SettingsTile(
                  icon: LucideIcons.messagesSquare,
                  label: 'Join our WhatsApp community',
                  onTap: _openWhatsApp,
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Icon(
                      LucideIcons.cpu,
                      size: 14,
                      color: c.mutedForeground,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'MUSIC ENGINE',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2.2,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: c.subtleFill,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      _ThemeOption(
                        label: 'On-Device',
                        icon: LucideIcons.smartphone,
                        selected: backendMode == BackendMode.standalone,
                        onTap: () {
                          ref
                              .read(backendModeProvider.notifier)
                              .setMode(BackendMode.standalone);
                          ref
                              .read(toastProvider.notifier)
                              .show('Switched to On-Device engine');
                        },
                      ),
                      _ThemeOption(
                        label: 'Custom Server',
                        icon: LucideIcons.server,
                        selected: backendMode == BackendMode.customServer,
                        onTap: () {
                          ref
                              .read(backendModeProvider.notifier)
                              .setMode(BackendMode.customServer);
                          ref
                              .read(toastProvider.notifier)
                              .show('Switched to Custom Server mode');
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  backendMode == BackendMode.standalone
                      ? 'Runs directly on your phone — streams, downloads, and synced lyrics work with no PC or external server.'
                      : 'Connects to a Songnest server (songnest serve) running on your local network.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: c.mutedForeground,
                  ),
                ),
                if (backendMode == BackendMode.customServer) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: c.border.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Music server URL',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: c.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _musicUrlCtrl,
                          keyboardType: TextInputType.url,
                          style: TextStyle(fontSize: 14, color: c.foreground),
                          decoration: const InputDecoration(
                            hintText: 'http://192.168.1.10:8787',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: _resetUrl,
                                style: OutlinedButton.styleFrom(
                                  shape: const StadiumBorder(),
                                  side: BorderSide(
                                    color: c.border.withValues(alpha: 0.7),
                                  ),
                                ),
                                child: Text(
                                  'Reset',
                                  style: TextStyle(color: c.foreground),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: _saveUrl,
                                style: FilledButton.styleFrom(
                                  backgroundColor: c.primary,
                                  foregroundColor: c.primaryForeground,
                                  shape: const StadiumBorder(),
                                ),
                                child: const Text('Save'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: selected ? c.background : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: selected ? c.foreground : c.mutedForeground,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? c.foreground : c.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  const _SettingsSwitchTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.subtleFill,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: c.foreground,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: c.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            activeThumbColor: c.primaryForeground,
            activeTrackColor: c.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _StorageRow extends StatelessWidget {
  const _StorageRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: c.mutedForeground)),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: c.foreground,
          ),
        ),
      ],
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badgeText,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? badgeText;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.subtleFill,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 18, color: c.mutedForeground),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: badgeText != null ? FontWeight.w700 : FontWeight.w400,
                    color: badgeText != null ? c.foreground : c.mutedForeground,
                  ),
                ),
              ),
              if (badgeText != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: c.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeText!,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: c.primaryForeground,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SurfaceStyleCard extends StatelessWidget {
  const _SurfaceStyleCard({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final SongnestSurfaceStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isGlass = style == SongnestSurfaceStyle.liquidGlass;
    return BouncyTap(
      haptic: true,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          gradient: isGlass
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    (selected ? c.primary : c.foreground)
                        .withValues(alpha: selected ? 0.20 : 0.08),
                    c.subtleFill,
                  ],
                )
              : null,
          color: isGlass
              ? null
              : (selected ? c.primary.withValues(alpha: 0.14) : c.subtleFill),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? c.primary
                : c.border.withValues(alpha: 0.45),
            width: selected ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isGlass ? LucideIcons.droplets : LucideIcons.layers,
                  size: 16,
                  color: selected ? c.primary : c.mutedForeground,
                ),
                const Spacer(),
                if (selected)
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: c.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.check,
                      size: 11,
                      color: c.primaryForeground,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              style.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: selected ? c.foreground : c.mutedForeground,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              style.subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.2,
                color: c.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassChoiceChip extends StatelessWidget {
  const _GlassChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return BouncyTap(
      haptic: true,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.primary.withValues(alpha: 0.18) : c.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? c.primary : c.border.withValues(alpha: 0.4),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? c.foreground : c.mutedForeground,
          ),
        ),
      ),
    );
  }
}
