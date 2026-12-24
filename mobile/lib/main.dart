import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app_shell.dart';
import 'app/providers.dart';
import 'core/storage/prefs_store.dart';
import 'core/theme/songnest_theme.dart';
import 'features/library/music_data_controller.dart';
import 'features/player/audio_engine.dart';
import 'features/player/player_controller.dart';
import 'features/widgets/home_widget_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

  final sharedPrefs = await SharedPreferences.getInstance();
  final prefsStore = PrefsStore(sharedPrefs);

  AudioEngine audioEngine;
  try {
    audioEngine = await SongnestAudioHandler.init();
  } catch (_) {
    audioEngine = DirectJustAudioEngine();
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
    final dynamicAccent = ref.watch(dynamicArtworkAccentProvider);
    final playfulMotion = ref.watch(playfulMotionProvider);
    final artPalette = ref.watch(activeArtworkPaletteProvider);
    ref.watch(homeWidgetSyncProvider);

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
        dynamicPrimary: dynPrimary,
        dynamicAccent: dynSecondary,
        playfulMotion: playfulMotion,
      ),
      darkTheme: SongnestTheme.dark(
        palette: palette,
        dynamicPrimary: dynPrimary,
        dynamicAccent: dynSecondary,
        playfulMotion: playfulMotion,
        amoled: amoledMode,
      ),
      themeMode: themeMode,
      home: const AppShell(),
    );
  }
}
