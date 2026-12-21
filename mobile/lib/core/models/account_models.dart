// Account, profile, sync, and release update models mirroring
// `web/src/lib/accounts.ts` and `web/src/lib/updates.ts`.

enum AccountsErrorCode {
  credentials,
  offline,
  unreachable,
  rateLimited,
  loggedOut,
  invalid,
  server,
}

class AccountsException implements Exception {
  const AccountsException(this.code, this.message, {this.url});

  final AccountsErrorCode code;
  final String message;
  final String? url;

  @override
  String toString() => 'AccountsException($code): $message';
}

class AccountSession {
  const AccountSession({
    required this.userId,
    required this.email,
    required this.accessToken,
    required this.accessExpiresAtMs,
  });

  final String userId;
  final String email;
  final String accessToken;
  final int accessExpiresAtMs;

  AccountSession copyWith({
    String? userId,
    String? email,
    String? accessToken,
    int? accessExpiresAtMs,
  }) {
    return AccountSession(
      userId: userId ?? this.userId,
      email: email ?? this.email,
      accessToken: accessToken ?? this.accessToken,
      accessExpiresAtMs: accessExpiresAtMs ?? this.accessExpiresAtMs,
    );
  }
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    this.avatarUrl,
    this.username,
  });

  final String id;
  final String email;
  final String? avatarUrl;
  final String? username;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      avatarUrl: json['avatar_url'] as String?,
      username: json['username'] as String?,
    );
  }
}

class LikeChange {
  const LikeChange({
    required this.trackId,
    required this.liked,
    required this.updatedAt,
    required this.title,
    required this.artist,
    required this.album,
    required this.cover,
  });

  final String trackId;
  final bool liked;
  final String updatedAt;
  final String title;
  final String artist;
  final String album;
  final String cover;

  Map<String, dynamic> toJson() => {
        'track_id': trackId,
        'liked': liked,
        'updated_at': updatedAt,
        'title': title,
        'artist': artist,
        'album': album,
        'cover': cover,
      };

  factory LikeChange.fromJson(Map<String, dynamic> json) {
    return LikeChange(
      trackId: json['track_id'] as String? ?? '',
      liked: json['liked'] as bool? ?? false,
      updatedAt: json['updated_at'] as String? ?? '',
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String? ?? '',
      cover: json['cover'] as String? ?? '',
    );
  }
}

class RemoteLike extends LikeChange {
  const RemoteLike({
    required super.trackId,
    required super.liked,
    required super.updatedAt,
    required super.title,
    required super.artist,
    required super.album,
    required super.cover,
    required this.version,
  });

  final int version;

  factory RemoteLike.fromJson(Map<String, dynamic> json) {
    return RemoteLike(
      trackId: json['track_id'] as String? ?? '',
      liked: json['liked'] as bool? ?? false,
      updatedAt: json['updated_at'] as String? ?? '',
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String? ?? '',
      cover: json['cover'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
    );
  }
}

class GithubDeviceStart {
  const GithubDeviceStart({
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

  factory GithubDeviceStart.fromJson(Map<String, dynamic> json) {
    return GithubDeviceStart(
      userCode: json['user_code'] as String? ?? '',
      verificationUri: json['verification_uri'] as String? ?? '',
      deviceCode: json['device_code'] as String? ?? '',
      expiresIn: (json['expires_in'] as num?)?.toInt() ?? 900,
      interval: (json['interval'] as num?)?.toInt() ?? 5,
    );
  }
}

class PushLikesResult {
  const PushLikesResult({
    required this.cursor,
    required this.applied,
    required this.skipped,
  });

  final int cursor;
  final int applied;
  final int skipped;
}

class PullLikesResult {
  const PullLikesResult({
    required this.changes,
    required this.cursor,
  });

  final List<RemoteLike> changes;
  final int cursor;
}
