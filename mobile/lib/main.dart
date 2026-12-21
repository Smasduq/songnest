import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app_shell.dart';
import 'app/providers.dart';
import 'core/storage/prefs_store.dart';
import 'core/theme/songnest_theme.dart';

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

  runApp(
    ProviderScope(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefsStore),
      ],
      child: const SongnestApp(),
    ),
  );
}

class SongnestApp extends ConsumerWidget {
  const SongnestApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'Songnest',
      debugShowCheckedModeBanner: false,
      theme: SongnestTheme.light(),
      darkTheme: SongnestTheme.dark(),
      themeMode: themeMode,
      home: const AppShell(),
    );
  }
}
