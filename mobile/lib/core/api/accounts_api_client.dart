import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/account_models.dart';
import '../models/music_models.dart';
import '../storage/prefs_store.dart';
import '../storage/secure_token_store.dart';

/// Max avatar upload size (matches server `SONGNEST_AVATAR_MAX_BYTES = 512 KiB`).
const int kAvatarMaxBytes = 512 * 1024;

/// Canonical cross-device sync key: `"dz:<deezerId>"` when known, else null.
String? canonicalSyncKey(Song song) {
  final dz = song.deezerId;
  if (dz != null && dz != 0) return 'dz:$dz';
  return null;
}

/// True for library rows without a Deezer ID (device-local, never uploaded).
bool isLocalOnly(Song song) =>
    song.id.startsWith('db-') && canonicalSyncKey(song) == null;

/// Build an uploadable like change from a song + liked flag.
LikeChange? toLikeChange(Song song, bool liked, {DateTime? at}) {
  final trackId = canonicalSyncKey(song);
  if (trackId == null) return null;
  return LikeChange(
    trackId: trackId,
    liked: liked,
    updatedAt: (at ?? DateTime.now()).toUtc().toIso8601String(),
    title: song.title,
    artist: song.artist,
    album: song.album,
    cover: song.coverUrl,
  );
}

/// Client for `songnest-accounts` (`https://api.songnest.smasduq.xyz` or local).
class AccountsApiClient {
  AccountsApiClient({
    required this.prefs,
    required this.tokenStore,
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final PrefsStore prefs;
  final TokenStore tokenStore;
  final http.Client Function() _clientFactory;

  static const _accessKey = 'accounts-access-token';
  static const _refreshKey = 'accounts-refresh-token';

  /// Single-flight refresh lock so concurrent requests don't double-rotate.
  Future<AccountSession>? _refreshInFlight;

  String get baseUrl => prefs.getAccountsUrl();

  Future<({int status, dynamic json})> _request(
    String method,
    String path, {
    Object? body,
    String contentType = 'application/json',
    String? token,
  }) async {
    final client = _clientFactory();
    try {
      final uri = Uri.parse('$baseUrl$path');
      final headers = <String, String>{
        'Content-Type': contentType,
        if (token != null) 'Authorization': 'Bearer $token',
      };
      late http.Response res;
      switch (method) {
        case 'GET':
          res = await client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 20));
          break;
        case 'POST':
          res = await client
              .post(uri, headers: headers, body: body)
              .timeout(const Duration(seconds: 20));
          break;
        case 'PUT':
          res = await client
              .put(uri, headers: headers, body: body)
              .timeout(const Duration(seconds: 20));
          break;
        case 'DELETE':
          res = await client
              .delete(uri, headers: headers, body: body)
              .timeout(const Duration(seconds: 20));
          break;
        default:
          throw UnsupportedError('Unsupported HTTP method $method');
      }
      dynamic parsed;
      if (res.body.isNotEmpty) {
        try {
          parsed = jsonDecode(res.body);
        } catch (_) {
          parsed = null;
        }
      }
      return (status: res.statusCode, json: parsed);
    } on TimeoutException {
      throw const AccountsException(
        AccountsErrorCode.unreachable,
        'The accounts server is taking too long — check your connection and try again.',
      );
    } on SocketException {
      throw const AccountsException(
        AccountsErrorCode.unreachable,
        "Can't reach the accounts server — check it's running and try again.",
      );
    } on http.ClientException {
      throw const AccountsException(
        AccountsErrorCode.unreachable,
        "Can't reach the accounts server — check it's running and try again.",
      );
    } finally {
      client.close();
    }
  }

  String? _serverMessage(dynamic json) {
    if (json is Map<String, dynamic> && json['error'] is String) {
      return json['error'] as String;
    }
    return null;
  }

  Never _failFor(int status, dynamic json, String fallback) {
    if (status == 429) {
      throw const AccountsException(
        AccountsErrorCode.rateLimited,
        'Too many attempts — wait a minute and try again.',
      );
    }
    if (status >= 500) {
      throw const AccountsException(
        AccountsErrorCode.server,
        'The server had a problem — try again in a bit.',
      );
    }
    throw AccountsException(
      AccountsErrorCode.invalid,
      _serverMessage(json) ?? fallback,
    );
  }

  Future<AccountSession> _storePair(Map<String, dynamic> pair) async {
    final user = pair['user'] as Map<String, dynamic>;
    final userId = user['id'] as String;
    final email = user['email'] as String;
    final accessToken = pair['access_token'] as String;
    final refreshToken = pair['refresh_token'] as String;
    final expiresIn = (pair['expires_in'] as num).toInt();
    final expiresAtMs =
        DateTime.now().millisecondsSinceEpoch + expiresIn * 1000;

    await tokenStore.write(_accessKey, accessToken);
    await tokenStore.write(_refreshKey, refreshToken);
    await prefs.setSessionMeta(
      StoredSessionMeta(
        userId: userId,
        email: email,
        accessExpiresAtMs: expiresAtMs,
      ),
    );
    return AccountSession(
      userId: userId,
      email: email,
      accessToken: accessToken,
      accessExpiresAtMs: expiresAtMs,
    );
  }

  Future<AccountSession?> loadSession() async {
    try {
      final meta = prefs.getSessionMeta();
      if (meta == null) return null;
      final access = await tokenStore.read(_accessKey);
      final refresh = await tokenStore.read(_refreshKey);
      if (access == null || refresh == null) return null;
      return AccountSession(
        userId: meta.userId,
        email: meta.email,
        accessToken: access,
        accessExpiresAtMs: meta.accessExpiresAtMs,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSession() async {
    await Future.wait([
      tokenStore.delete(_accessKey),
      tokenStore.delete(_refreshKey),
      prefs.clearSessionMeta(),
    ]);
  }

  Future<AccountSession> signup(String email, String password) async {
    final res = await _request(
      'POST',
      '/auth/signup',
      body: jsonEncode({'email': email, 'password': password}),
    );
    if (res.status == 201 && res.json is Map<String, dynamic>) {
      return _storePair(res.json as Map<String, dynamic>);
    }
    _failFor(res.status, res.json, "Couldn't create your account.");
  }

  Future<AccountSession> login(String email, String password) async {
    final res = await _request(
      'POST',
      '/auth/login',
      body: jsonEncode({'email': email, 'password': password}),
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      return _storePair(res.json as Map<String, dynamic>);
    }
    if (res.status == 401) {
      throw const AccountsException(
        AccountsErrorCode.credentials,
        'Wrong email or password — try again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't log you in.");
  }

  Future<({String url, String? state})> fetchAuthorizeUrl(
    String provider,
    String redirectUri,
  ) async {
    final encoded = Uri.encodeQueryComponent(redirectUri);
    final res = await _request(
      'GET',
      '/auth/$provider/start?redirect_uri=$encoded',
    );
    if (res.status != 200 || res.json is! Map<String, dynamic>) {
      _failFor(res.status, res.json, "Login isn't available right now.");
    }
    final url = (res.json as Map<String, dynamic>)['authorize_url'];
    if (url is! String || url.isEmpty) {
      throw const AccountsException(
        AccountsErrorCode.server,
        "Login isn't available right now.",
      );
    }
    final state = Uri.tryParse(url)?.queryParameters['state'];
    return (url: url, state: state);
  }

  Future<AccountSession> exchangeOAuthCode({
    required String provider,
    required String code,
    required String redirectUri,
    String? expectedState,
    String? returnedState,
  }) async {
    if (expectedState != null &&
        returnedState != null &&
        expectedState != returnedState) {
      throw const AccountsException(
        AccountsErrorCode.invalid,
        'Login expired — try again.',
      );
    }
    final res = await _request(
      'POST',
      '/auth/$provider/callback',
      body: jsonEncode({'code': code, 'redirect_uri': redirectUri}),
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      return _storePair(res.json as Map<String, dynamic>);
    }
    _failFor(res.status, res.json, "Couldn't log you in.");
  }

  Future<GithubDeviceStart> startGithubDevice() async {
    final res = await _request(
      'POST',
      '/auth/github/device/start',
      body: jsonEncode({}),
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      return GithubDeviceStart.fromJson(res.json as Map<String, dynamic>);
    }
    _failFor(res.status, res.json, "GitHub login isn't available right now.");
  }

  Future<AccountSession?> pollGithubDevice(String deviceCode) async {
    final res = await _request(
      'POST',
      '/auth/github/device/poll',
      body: jsonEncode({'device_code': deviceCode}),
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      return _storePair(res.json as Map<String, dynamic>);
    }
    if (res.status == 202) return null;
    _failFor(res.status, res.json, 'GitHub login expired or was denied.');
  }

  Future<AccountSession> ensureSession() async {
    final session = await loadSession();
    if (session == null) {
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        "You're logged out — log in to sync.",
      );
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (session.accessExpiresAtMs - nowMs > 60000) return session;

    if (_refreshInFlight != null) return _refreshInFlight!;
    final future = _refreshNow();
    _refreshInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    }
  }

  Future<AccountSession> _refreshNow() async {
    final refreshToken = await tokenStore.read(_refreshKey);
    if (refreshToken == null) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        "You're logged out — log in to sync.",
      );
    }
    final res = await _request(
      'POST',
      '/auth/refresh',
      body: jsonEncode({'refresh_token': refreshToken}),
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      return _storePair(res.json as Map<String, dynamic>);
    }
    if (res.status == 401) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        'Your login expired — please log in again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't refresh your login.");
  }

  Future<void> logout() async {
    try {
      final refreshToken = await tokenStore.read(_refreshKey);
      if (refreshToken != null) {
        await _request(
          'POST',
          '/auth/logout',
          body: jsonEncode({'refresh_token': refreshToken}),
        );
      }
    } catch (_) {
      // Best-effort revocation; local wipe always runs.
    }
    await clearSession();
  }

  Future<UserProfile> fetchProfile() async {
    final session = await ensureSession();
    final res = await _request('GET', '/me', token: session.accessToken);
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      return UserProfile.fromJson(res.json as Map<String, dynamic>);
    }
    if (res.status == 401) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        'Your login expired — please log in again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't load your profile.");
  }

  Future<String> uploadAvatar(Uint8List bytes, String contentType) async {
    final session = await ensureSession();
    final res = await _request(
      'PUT',
      '/me/avatar',
      body: bytes,
      contentType: contentType,
      token: session.accessToken,
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      return (res.json as Map<String, dynamic>)['avatar_url'] as String;
    }
    if (res.status == 401) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        'Your login expired — please log in again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't upload your picture.");
  }

  Future<void> deleteAvatar() async {
    final session = await ensureSession();
    final res =
        await _request('DELETE', '/me/avatar', token: session.accessToken);
    if (res.status == 200) return;
    if (res.status == 401) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        'Your login expired — please log in again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't remove your picture.");
  }

  Future<({String email, String? username})> changeEmail(String email) async {
    final session = await ensureSession();
    final res = await _request(
      'PUT',
      '/me/email',
      body: jsonEncode({'email': email}),
      token: session.accessToken,
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      final body = res.json as Map<String, dynamic>;
      final updatedEmail = body['email'] as String;
      await prefs.updateStoredEmail(updatedEmail);
      return (email: updatedEmail, username: body['username'] as String?);
    }
    if (res.status == 401) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        'Your login expired — please log in again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't change your email.");
  }

  Future<String> setUsername(String username) async {
    final session = await ensureSession();
    final res = await _request(
      'PUT',
      '/me/username',
      body: jsonEncode({'username': username}),
      token: session.accessToken,
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      return (res.json as Map<String, dynamic>)['username'] as String? ??
          username.trim();
    }
    if (res.status == 401) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        'Your login expired — please log in again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't save your username.");
  }

  Future<PushLikesResult> pushLikes(List<LikeChange> changes) async {
    final session = await ensureSession();
    final res = await _request(
      'POST',
      '/sync/likes',
      body: jsonEncode({'changes': changes.map((c) => c.toJson()).toList()}),
      token: session.accessToken,
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      final body = res.json as Map<String, dynamic>;
      return PushLikesResult(
        cursor: (body['cursor'] as num?)?.toInt() ?? 0,
        applied: (body['applied'] as num?)?.toInt() ?? 0,
        skipped: (body['skipped'] as num?)?.toInt() ?? 0,
      );
    }
    if (res.status == 401) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        'Your login expired — please log in again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't upload likes.");
  }

  Future<PullLikesResult> pullLikes(int since) async {
    final session = await ensureSession();
    final res = await _request(
      'GET',
      '/sync/likes?since=$since',
      token: session.accessToken,
    );
    if (res.status == 200 && res.json is Map<String, dynamic>) {
      final body = res.json as Map<String, dynamic>;
      final raw = body['changes'] as List<dynamic>? ?? const [];
      return PullLikesResult(
        changes: raw
            .whereType<Map<String, dynamic>>()
            .map(RemoteLike.fromJson)
            .toList(),
        cursor: (body['cursor'] as num?)?.toInt() ?? since,
      );
    }
    if (res.status == 401) {
      await clearSession();
      throw const AccountsException(
        AccountsErrorCode.loggedOut,
        'Your login expired — please log in again.',
      );
    }
    _failFor(res.status, res.json, "Couldn't download likes.");
  }
}
