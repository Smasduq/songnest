import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/accounts_api_client.dart';
import '../core/api/music_api_client.dart';
import '../core/artwork/artwork_color_extractor.dart';
import '../core/models/music_models.dart';
import '../core/native/native_backend_channel.dart';
import '../core/storage/prefs_store.dart';
import '../core/storage/secure_token_store.dart';

/// Must be overridden in `ProviderScope` at startup (or in tests).
final prefsStoreProvider = Provider<PrefsStore>(
  (ref) => throw UnimplementedError('prefsStoreProvider must be overridden'),
);

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

final musicApiProvider = Provider<MusicApiClient>((ref) {
  final prefs = ref.watch(prefsStoreProvider);
  return MusicApiClient(baseUrlProvider: prefs.getMusicServerUrl);
});

final accountsApiProvider = Provider<AccountsApiClient>((ref) {
  final prefs = ref.watch(prefsStoreProvider);
  final tokens = ref.watch(tokenStoreProvider);
  return AccountsApiClient(prefs: prefs, tokenStore: tokens);
});

final artworkColorExtractorProvider = Provider<ArtworkColorExtractor>(
  (ref) => ArtworkColorExtractor(),
);

final nativeBackendChannelProvider = Provider<NativeBackendChannel>(
  (ref) => NativeBackendChannel(),
);

final nativeBackendStatusProvider = FutureProvider<NativeBackendStatus>(
  (ref) => ref.watch(nativeBackendChannelProvider).fetchStatus(),
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(prefsStoreProvider).getThemeMode();

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    await ref.read(prefsStoreProvider).setThemeMode(mode);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class ServerBootState {
  const ServerBootState({
    this.health,
    this.checking = true,
    this.attempts = 0,
    this.lastError,
  });

  final HealthStatus? health;
  final bool checking;
  final int attempts;
  final String? lastError;

  bool get isOnline => health != null;

  ServerBootState copyWith({
    HealthStatus? health,
    bool clearHealth = false,
    bool? checking,
    int? attempts,
    String? lastError,
    bool clearError = false,
  }) {
    return ServerBootState(
      health: clearHealth ? null : (health ?? this.health),
      checking: checking ?? this.checking,
      attempts: attempts ?? this.attempts,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Bootstraps connection to the on-device (or LAN) music server using the
/// exact exponential backoff from `web/src/App.tsx`:
/// 1s, 2s, 4s, then 8s up to 9 retries (~1 min) for slower 32-bit phones.
class ServerHealthController extends Notifier<ServerBootState> {
  Timer? _retryTimer;
  bool _disposed = false;
  int _generation = 0;

  @override
  ServerBootState build() {
    ref.onDispose(() {
      _disposed = true;
      _retryTimer?.cancel();
    });
    Future.microtask(boot);
    return const ServerBootState();
  }

  Future<void> boot({bool resetAttempts = true}) async {
    _retryTimer?.cancel();
    final gen = ++_generation;
    if (resetAttempts) {
      state = state.copyWith(checking: true, attempts: 0, clearError: true);
    }
    await _probe(gen, resetAttempts ? 0 : state.attempts);
  }

  Future<void> _probe(int gen, int attempt) async {
    if (_disposed || gen != _generation) return;
    try {
      final health = await ref.read(musicApiProvider).fetchHealth();
      if (_disposed || gen != _generation) return;
      state = ServerBootState(
        health: health,
        checking: false,
        attempts: attempt,
      );
    } catch (e) {
      if (_disposed || gen != _generation) return;
      state = state.copyWith(
        clearHealth: true,
        checking: false,
        attempts: attempt,
        lastError: e.toString(),
      );
      if (attempt >= 9) return;
      final delayMs = math.min(1000 * (1 << attempt), 8000);
      _retryTimer = Timer(
        Duration(milliseconds: delayMs),
        () => unawaited(_probe(gen, attempt + 1)),
      );
    }
  }
}

final serverHealthProvider =
    NotifierProvider<ServerHealthController, ServerBootState>(
  ServerHealthController.new,
);
