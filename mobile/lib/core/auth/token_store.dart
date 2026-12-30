import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'accounts_api.dart';

const _kAccessToken = 'songnest_access_token';
const _kRefreshToken = 'songnest_refresh_token';
const _kAccessExpiresAt = 'songnest_access_expires_at';
const _kUserEmail = 'songnest_user_email';
const _kUserId = 'songnest_user_id';
const _kUsername = 'songnest_username';

class TokenStore {
  TokenStore({FlutterSecureStorage? storage, AccountsApi? api})
      : _storage = storage ?? const FlutterSecureStorage(),
        _api = api ?? AccountsApi();

  final FlutterSecureStorage _storage;
  final AccountsApi _api;

  Future<void> saveTokens(TokenPair pair) async {
    final expiresAt = DateTime.now()
        .add(Duration(seconds: pair.expiresIn))
        .millisecondsSinceEpoch;
    await Future.wait([
      _storage.write(key: _kAccessToken, value: pair.accessToken),
      _storage.write(key: _kRefreshToken, value: pair.refreshToken),
      _storage.write(key: _kAccessExpiresAt, value: '$expiresAt'),
      _storage.write(key: _kUserEmail, value: pair.user.email),
      _storage.write(key: _kUserId, value: pair.user.id),
      _storage.write(
          key: _kUsername, value: pair.user.username ?? ''),
    ]);
  }

  Future<void> clearAll() async {
    await Future.wait([
      _storage.delete(key: _kAccessToken),
      _storage.delete(key: _kRefreshToken),
      _storage.delete(key: _kAccessExpiresAt),
      _storage.delete(key: _kUserEmail),
      _storage.delete(key: _kUserId),
      _storage.delete(key: _kUsername),
    ]);
  }

  Future<String?> get refreshToken => _storage.read(key: _kRefreshToken);
  Future<String?> get userEmail => _storage.read(key: _kUserEmail);
  Future<String?> get userId => _storage.read(key: _kUserId);
  Future<String?> get username => _storage.read(key: _kUsername);

  Future<String?> getAccessToken() async {
    final token = await _storage.read(key: _kAccessToken);
    if (token == null) return null;

    final expiresAtStr = await _storage.read(key: _kAccessExpiresAt);
    if (expiresAtStr != null) {
      final expiresAt = int.tryParse(expiresAtStr) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      // Refresh 60 seconds before expiry.
      if (now < expiresAt - 60000) return token;
    }

    // Token expired or about to — try refreshing.
    final refresh = await _storage.read(key: _kRefreshToken);
    if (refresh == null) return null;

    try {
      final pair = await _api.refresh(refresh);
      await saveTokens(pair);
      return pair.accessToken;
    } on AccountsApiException catch (e) {
      if (e.statusCode == 401) {
        await clearAll();
        return null;
      }
      rethrow;
    }
  }

  Future<bool> get hasTokens async {
    final access = await _storage.read(key: _kAccessToken);
    final refresh = await _storage.read(key: _kRefreshToken);
    return access != null && refresh != null;
  }

  /// Decode the JWT payload without verification (for expiry check only).
  static Map<String, dynamic>? decodeJwtPayload(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      var payload = parts[1];
      // Pad to multiple of 4.
      switch (payload.length % 4) {
        case 2:
          payload += '==';
          break;
        case 3:
          payload += '=';
          break;
      }
      final decoded = utf8.decode(base64Url.decode(payload));
      return jsonDecode(decoded) as Map<String, dynamic>?;
    } catch (_) {
      return null;
    }
  }
}
