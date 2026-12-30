import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:window_manager/legacy.dart';

import 'app/app_shell.dart';
import 'app/desktop_shell.dart';
import 'app/providers.dart';
import 'core/models/music_models.dart';
import 'core/platform/platform_utils.dart';
import 'core/storage/prefs_store.dart';
import 'core/theme/songnest_theme.dart';
import 'features/library/music_data_controller.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/player/audio_engine.dart';
import 'features/player/player_controller.dart';
import 'features/widgets/home_widget_controller.dart';
import 'shared/widgets/liquid_glass.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(LiquidGlassShaderCache.precache());
  if (isMobile) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
    );
  }

  if (isDesktop) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await windowManager.ensureInitialized();
    const windowOptions = WindowOptions(
      size: Size(1200, 800),
      minimumSize: Size(900, 600),
      center: true,
      title: 'Songnest',
      titleBarStyle: TitleBarStyle.normal,
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  final sharedPrefs = await SharedPreferences.getInstance();
  final prefsStore = PrefsStore(sharedPrefs);

  AudioEngine audioEngine;
  if (isDesktop) {
    audioEngine = _DesktopPreviewAudioEngine();
  } else {
    try {
      audioEngine = await SongnestAudioHandler.init();
    } catch (e) {
      debugPrint('AudioService.init failed: $e');
      audioEngine = DirectJustAudioEngine();
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefsStore),
        audioEngineProvider.overrideWithValue(audioEngine),
        onTrackRemovedProvider.overrideWith(
          (ref) => (songId) =>
              ref.read(playerProvider.notifier).removeFromQueue(songId),
        ),
      ],
      child: const SongnestApp(),
    ),
  );
}

class SongnestApp extends ConsumerStatefulWidget {
  const SongnestApp({super.key});

  @override
  ConsumerState<SongnestApp> createState() => _SongnestAppState();
}

class _SongnestAppState extends ConsumerState<SongnestApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      ref.read(playerProvider.notifier).persistPlaybackPosition(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final amoledMode = ref.watch(amoledModeProvider);
    final palette = ref.watch(themePaletteProvider);
    final font = ref.watch(fontFamilyProvider);
    final onboardingDone = ref.watch(onboardingCompletedProvider);
    final dynamicAccent = ref.watch(dynamicArtworkAccentProvider);
    final playfulMotion = ref.watch(playfulMotionProvider);
    final liquidGlass = ref.watch(liquidGlassConfigProvider);
    final artPalette = ref.watch(activeArtworkPaletteProvider);
    if (isMobile) ref.watch(homeWidgetSyncProvider);

    ref.listen<String?>(
      playerProvider.select((s) => s.currentTrack?.coverUrl),
      (_, nextCover) {
        unawaited(
          ref
              .read(activeArtworkPaletteProvider.notifier)
              .updateForCover(nextCover),
        );
      },
    );

    final dynPrimary = dynamicAccent ? artPalette?.first : null;
    final dynSecondary = dynamicAccent ? artPalette?.second : null;

    return MaterialApp(
      title: 'Songnest',
      debugShowCheckedModeBanner: false,
      theme: SongnestTheme.light(
        palette: palette,
        font: font,
        dynamicPrimary: dynPrimary,
        dynamicAccent: dynSecondary,
        playfulMotion: playfulMotion,
        liquidGlass: liquidGlass,
      ),
      darkTheme: SongnestTheme.dark(
        palette: palette,
        font: font,
        dynamicPrimary: dynPrimary,
        dynamicAccent: dynSecondary,
        playfulMotion: playfulMotion,
        amoled: amoledMode,
        liquidGlass: liquidGlass,
      ),
      themeMode: themeMode,
      home: onboardingDone
          ? (isDesktop ? const DesktopShell() : const AppShell())
          : OnboardingScreen(
              onFinished: () => ref
                  .read(onboardingCompletedProvider.notifier)
                  .setCompleted(true),
            ),
    );
  }
}

/// Lightweight ticking audio engine for desktop UI preview (where
/// mobile-only `audio_service` notification controls are unavailable).
class _DesktopPreviewAudioEngine extends FakeAudioEngine {
  Timer? _ticker;

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!isPlaying) return;
      final next = position + const Duration(milliseconds: 250);
      if (duration > Duration.zero && next >= duration) {
        setFakePosition(duration);
        pause();
        emitCompleted();
      } else {
        setFakePosition(next);
      }
    });
  }

  @override
  Future<void> loadAndPlay(
    Song track, {
    Duration startAt = Duration.zero,
  }) async {
    await super.loadAndPlay(track, startAt: startAt);
    _startTicker();
  }

  @override
  Future<void> play() async {
    await super.play();
    _startTicker();
  }

  @override
  Future<void> pause() async {
    _ticker?.cancel();
    await super.pause();
  }

  @override
  Future<void> stop() async {
    _ticker?.cancel();
    await super.stop();
  }

  @override
  Future<void> dispose() async {
    _ticker?.cancel();
    await super.dispose();
  }
}
