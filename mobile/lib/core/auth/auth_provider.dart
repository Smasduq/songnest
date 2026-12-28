import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'accounts_api.dart';
import 'token_store.dart';

sealed class AuthState {
  const AuthState();
}

class AuthGuest extends AuthState {
  const AuthGuest();
}

class AuthAuthenticated extends AuthState {
  const AuthAuthenticated({
    required this.email,
    this.username,
    this.userId,
  });

  final String email;
  final String? username;
  final String? userId;
}

class AuthLoading extends AuthState {
  const AuthLoading();
}

class AuthController extends AsyncNotifier<AuthState> {
  late final TokenStore _tokenStore;
  late final AccountsApi _api;

  @override
  Future<AuthState> build() async {
    _tokenStore = ref.watch(tokenStoreProvider);
    _api = ref.watch(accountsApiProvider);

    final hasTokens = await _tokenStore.hasTokens;
    if (!hasTokens) return const AuthGuest();

    final email = await _tokenStore.userEmail;
    final username = await _tokenStore.username;
    final userId = await _tokenStore.userId;
    if (email == null || email.isEmpty) return const AuthGuest();

    return AuthAuthenticated(
      email: email,
      username: username,
      userId: userId,
    );
  }

  Future<void> signUp(String email, String password) async {
    state = const AsyncData(AuthLoading());
    try {
      final pair = await _api.signup(email.trim(), password);
      await _tokenStore.saveTokens(pair);
      state = AsyncData(AuthAuthenticated(
        email: pair.user.email,
        username: pair.user.username,
        userId: pair.user.id,
      ));
    } catch (e) {
      state = AsyncError(e, StackTrace.current);
      // Re-resolve to guest so UI can retry.
      state = const AsyncData(AuthGuest());
      rethrow;
    }
  }

  Future<void> signIn(String email, String password) async {
    state = const AsyncData(AuthLoading());
    try {
      final pair = await _api.login(email.trim(), password);
      await _tokenStore.saveTokens(pair);
      state = AsyncData(AuthAuthenticated(
        email: pair.user.email,
        username: pair.user.username,
        userId: pair.user.id,
      ));
    } catch (e) {
      state = AsyncError(e, StackTrace.current);
      state = const AsyncData(AuthGuest());
      rethrow;
    }
  }

  Future<void> completeOAuthLogin(TokenPair pair) async {
    await _tokenStore.saveTokens(pair);
    state = AsyncData(AuthAuthenticated(
      email: pair.user.email,
      username: pair.user.username,
      userId: pair.user.id,
    ));
  }

  Future<void> signOut() async {
    final refresh = await _tokenStore.refreshToken;
    if (refresh != null) {
      try {
        await _api.logout(refresh);
      } catch (_) {
        // Best-effort server-side revocation.
      }
    }
    await _tokenStore.clearAll();
    state = const AsyncData(AuthGuest());
  }
}

final accountsApiProvider = Provider<AccountsApi>(
  (ref) => AccountsApi(),
);

final tokenStoreProvider = Provider<TokenStore>(
  (ref) => TokenStore(api: ref.watch(accountsApiProvider)),
);

final authProvider = AsyncNotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

final isAuthenticatedProvider = Provider<bool>((ref) {
  final auth = ref.watch(authProvider);
  return auth.value is AuthAuthenticated;
});
