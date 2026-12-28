import 'dart:convert';
import 'package:http/http.dart' as http;

const String kDefaultAccountsUrl = 'https://api.songnest.smasduq.xyz';

class AccountsApiException implements Exception {
  const AccountsApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class TokenPair {
  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.user,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final UserView user;

  factory TokenPair.fromJson(Map<String, dynamic> json) => TokenPair(
        accessToken: json['access_token'] as String? ?? '',
        refreshToken: json['refresh_token'] as String? ?? '',
        expiresIn: (json['expires_in'] as num?)?.toInt() ?? 900,
        user: UserView.fromJson(json['user'] as Map<String, dynamic>? ?? {}),
      );
}

class UserView {
  const UserView({
    required this.id,
    required this.email,
    this.avatarUrl,
    this.username,
  });

  final String id;
  final String email;
  final String? avatarUrl;
  final String? username;

  factory UserView.fromJson(Map<String, dynamic> json) => UserView(
        id: json['id']?.toString() ?? '',
        email: json['email'] as String? ?? '',
        avatarUrl: json['avatar_url'] as String?,
        username: json['username'] as String?,
      );
}

class PullResponse {
  const PullResponse({required this.changes, required this.cursor});

  final List<LikeRecord> changes;
  final int cursor;

  factory PullResponse.fromJson(Map<String, dynamic> json) => PullResponse(
        changes: (json['changes'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(LikeRecord.fromJson)
            .toList(),
        cursor: (json['cursor'] as num?)?.toInt() ?? 0,
      );
}

class LikeRecord {
  const LikeRecord({
    required this.trackId,
    required this.liked,
    required this.updatedAt,
    required this.version,
    this.title = '',
    this.artist = '',
    this.album = '',
    this.cover = '',
    this.duration = 0,
  });

  final String trackId;
  final bool liked;
  final String updatedAt;
  final int version;
  final String title;
  final String artist;
  final String album;
  final String cover;
  final int duration;

  factory LikeRecord.fromJson(Map<String, dynamic> json) => LikeRecord(
        trackId: json['track_id'] as String? ?? '',
        liked: json['liked'] as bool? ?? true,
        updatedAt: json['updated_at']?.toString() ?? '',
        version: (json['version'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        artist: json['artist'] as String? ?? '',
        album: json['album'] as String? ?? '',
        cover: json['cover'] as String? ?? '',
        duration: (json['duration'] as num?)?.toInt() ?? 0,
      );
}

class GitHubDeviceStart {
  const GitHubDeviceStart({
    required this.userCode,
    required this.verificationUri,
    required this.deviceCode,
    required this.expiresIn,
    required this.interval,
  });

  final String userCode;
  final String verificationUri;
  final String deviceCode;
  final int expiresIn;
  final int interval;

  factory GitHubDeviceStart.fromJson(Map<String, dynamic> json) =>
      GitHubDeviceStart(
        userCode: json['user_code'] as String? ?? '',
        verificationUri: json['verification_uri'] as String? ?? '',
        deviceCode: json['device_code'] as String? ?? '',
        expiresIn: (json['expires_in'] as num?)?.toInt() ?? 300,
        interval: (json['interval'] as num?)?.toInt() ?? 5,
      );
}

class GitHubDevicePendingException implements Exception {}

class PushResponse {
  const PushResponse({
    required this.cursor,
    required this.applied,
    required this.skipped,
  });

  final int cursor;
  final int applied;
  final int skipped;

  factory PushResponse.fromJson(Map<String, dynamic> json) => PushResponse(
        cursor: (json['cursor'] as num?)?.toInt() ?? 0,
        applied: (json['applied'] as num?)?.toInt() ?? 0,
        skipped: (json['skipped'] as num?)?.toInt() ?? 0,
      );
}

class AccountsApi {
  AccountsApi({String? baseUrl})
      : _baseUrl = (baseUrl ?? kDefaultAccountsUrl).replaceAll(RegExp(r'/+$'), '');

  final String _baseUrl;

  Future<T> _withClient<T>(Future<T> Function(http.Client client) fn) async {
    final client = http.Client();
    try {
      return await fn(client);
    } finally {
      client.close();
    }
  }

  Map<String, String> _authHeaders(String accessToken) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $accessToken',
      };

  Future<TokenPair> signup(String email, String password) {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$_baseUrl/auth/signup'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 400) {
        final body = _tryDecodeBody(res.body);
        throw AccountsApiException(
          body ?? 'Invalid email or password',
          statusCode: 400,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final body = _tryDecodeBody(res.body);
        throw AccountsApiException(
          body ?? 'Signup failed (${res.statusCode})',
          statusCode: res.statusCode,
        );
      }
      return TokenPair.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  Future<TokenPair> login(String email, String password) {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$_baseUrl/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 401) {
        throw const AccountsApiException(
          'Invalid email or password',
          statusCode: 401,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final body = _tryDecodeBody(res.body);
        throw AccountsApiException(
          body ?? 'Login failed (${res.statusCode})',
          statusCode: res.statusCode,
        );
      }
      return TokenPair.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  Future<TokenPair> refresh(String refreshToken) {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$_baseUrl/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 401) {
        throw const AccountsApiException(
          'Session expired',
          statusCode: 401,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw AccountsApiException(
          'Token refresh failed (${res.statusCode})',
          statusCode: res.statusCode,
        );
      }
      return TokenPair.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  Future<void> logout(String refreshToken) {
    return _withClient((client) async {
      await client
          .post(
            Uri.parse('$_baseUrl/auth/logout'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 10));
    });
  }

  Future<UserView> me(String accessToken) {
    return _withClient((client) async {
      final res = await client
          .get(
            Uri.parse('$_baseUrl/me'),
            headers: _authHeaders(accessToken),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 401) {
        throw const AccountsApiException('Unauthorized', statusCode: 401);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw AccountsApiException(
          'Failed to fetch profile (${res.statusCode})',
          statusCode: res.statusCode,
        );
      }
      return UserView.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  Future<PullResponse> pullLikes(String accessToken, {int since = 0}) {
    return _withClient((client) async {
      final uri = Uri.parse('$_baseUrl/sync/likes')
          .replace(queryParameters: {'since': '$since'});
      final res = await client
          .get(uri, headers: _authHeaders(accessToken))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 401) {
        throw const AccountsApiException('Unauthorized', statusCode: 401);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw AccountsApiException(
          'Pull sync failed (${res.statusCode})',
          statusCode: res.statusCode,
        );
      }
      return PullResponse.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  Future<PushResponse> pushLikes(
    String accessToken,
    List<Map<String, dynamic>> changes,
  ) {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$_baseUrl/sync/likes'),
            headers: _authHeaders(accessToken),
            body: jsonEncode({'changes': changes}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 401) {
        throw const AccountsApiException('Unauthorized', statusCode: 401);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw AccountsApiException(
          'Push sync failed (${res.statusCode})',
          statusCode: res.statusCode,
        );
      }
      return PushResponse.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  Future<String> googleStartUrl({required String returnTo}) {
    return _withClient((client) async {
      final uri = Uri.parse('$_baseUrl/auth/google/start').replace(
        queryParameters: {
          'redirect_uri': '$_baseUrl/auth/google/web-callback',
          'return_to': returnTo,
        },
      );
      final res = await client.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final body = _tryDecodeBody(res.body);
        throw AccountsApiException(
          body ?? 'Google login is not available',
          statusCode: res.statusCode,
        );
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return json['authorize_url'] as String;
    });
  }

  Future<GitHubDeviceStart> githubDeviceStart() {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$_baseUrl/auth/github/device/start'),
            headers: {'Content-Type': 'application/json'},
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final body = _tryDecodeBody(res.body);
        throw AccountsApiException(
          body ?? 'GitHub login is not available',
          statusCode: res.statusCode,
        );
      }
      return GitHubDeviceStart.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  Future<TokenPair> githubDevicePoll(String deviceCode) {
    return _withClient((client) async {
      final res = await client
          .post(
            Uri.parse('$_baseUrl/auth/github/device/poll'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'device_code': deviceCode}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 202) {
        throw GitHubDevicePendingException();
      }
      if (res.statusCode == 410) {
        throw const AccountsApiException(
          'GitHub login expired — start over',
          statusCode: 410,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final body = _tryDecodeBody(res.body);
        throw AccountsApiException(
          body ?? 'GitHub login failed',
          statusCode: res.statusCode,
        );
      }
      return TokenPair.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    });
  }

  String? _tryDecodeBody(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map<String, dynamic>) {
        return json['error'] as String? ?? json['message'] as String?;
      }
    } catch (_) {}
    final trimmed = body.trim();
    return trimmed.isNotEmpty && trimmed.length < 200 ? trimmed : null;
  }
}
