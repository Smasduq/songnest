/// Core domain models mirroring `web/src/lib/api.ts` and `crates/server`.
class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.coverUrl,
    required this.streamUrl,
    this.deezerId,
    this.streamHeaders = const {},
  });

  final String id;
  final String title;
  final String artist;
  final String album;

  /// Duration in seconds.
  final int duration;
  final String coverUrl;
  final String streamUrl;

  /// Deezer ID when known (search hits, library rows); null otherwise.
  final int? deezerId;

  /// Optional HTTP headers (e.g. matching User-Agent) required when streaming
  /// [streamUrl] via ExoPlayer / `just_audio`.
  final Map<String, String> streamHeaders;

  Song copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    int? duration,
    String? coverUrl,
    String? streamUrl,
    int? deezerId,
    bool clearDeezerId = false,
    Map<String, String>? streamHeaders,
  }) {
    return Song(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      duration: duration ?? this.duration,
      coverUrl: coverUrl ?? this.coverUrl,
      streamUrl: streamUrl ?? this.streamUrl,
      deezerId: clearDeezerId ? null : (deezerId ?? this.deezerId),
      streamHeaders: streamHeaders ?? this.streamHeaders,
    );
  }

  Map<String, dynamic> toJson({bool includeStreamUrl = false}) => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'duration': duration,
        'coverUrl': coverUrl,
        if (includeStreamUrl) 'streamUrl': streamUrl,
        if (deezerId != null) 'deezerId': deezerId,
      };

  factory Song.fromJson(Map<String, dynamic> json) {
    final rawDz = json['deezerId'];
    int? dz;
    if (rawDz is int && rawDz != 0) {
      dz = rawDz;
    } else if (rawDz is num && rawDz.toInt() != 0) {
      dz = rawDz.toInt();
    }
    return Song(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String? ?? '',
      duration: (json['duration'] as num?)?.round() ?? 0,
      coverUrl: json['coverUrl'] as String? ?? '',
      streamUrl: json['streamUrl'] as String? ?? '',
      deezerId: dz,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Song &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          duration == other.duration &&
          coverUrl == other.coverUrl &&
          streamUrl == other.streamUrl &&
          deezerId == other.deezerId;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        artist,
        album,
        duration,
        coverUrl,
        streamUrl,
        deezerId,
      );
}

class SearchHit {
  const SearchHit({
    required this.dz,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.cover,
  });

  final int dz;
  final String title;
  final String artist;
  final String album;
  final int duration;
  final String cover;

  factory SearchHit.fromJson(Map<String, dynamic> json) {
    return SearchHit(
      dz: (json['dz'] as num).toInt(),
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String? ?? '',
      duration: (json['duration'] as num?)?.round() ?? 0,
      cover: json['cover'] as String? ?? '',
    );
  }

  Song toSong() => Song(
        id: 'dz-$dz',
        title: title,
        artist: artist,
        album: album,
        duration: duration,
        coverUrl: cover,
        streamUrl: '',
        deezerId: dz,
      );
}

class LikedRow {
  const LikedRow({
    required this.key,
    required this.title,
    required this.artist,
    required this.album,
    required this.cover,
    this.duration = 0,
  });

  final String key;
  final String title;
  final String artist;
  final String album;
  final String cover;
  final int duration;

  factory LikedRow.fromJson(Map<String, dynamic> json) {
    return LikedRow(
      key: json['key'] as String? ?? '',
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String? ?? '',
      cover: json['cover'] as String? ?? '',
      duration: (json['duration'] as num?)?.toInt() ?? 0,
    );
  }

  Song toSong({List<Song> library = const []}) {
    if (key.startsWith('dz:')) {
      final raw = key.substring(3);
      final parsed = int.tryParse(raw);
      return Song(
        id: 'dz-$raw',
        title: title,
        artist: artist,
        album: album,
        duration: duration,
        coverUrl: cover,
        streamUrl: '',
        deezerId: parsed,
      );
    }
    if (key.startsWith('db:')) {
      final dbId = 'db-${key.substring(3)}';
      for (final track in library) {
        if (track.id == dbId) return track;
      }
    }
    return Song(
      id: key,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      coverUrl: cover,
      streamUrl: '',
      deezerId: null,
    );
  }
}

class DownloadJob {
  const DownloadJob({
    required this.id,
    required this.deezerId,
    required this.videoId,
    required this.status,
    required this.progress,
    required this.error,
  });

  final int id;
  final int deezerId;
  final String videoId;
  final String status;
  final int progress;
  final String error;

  factory DownloadJob.fromJson(Map<String, dynamic> json) {
    return DownloadJob(
      id: (json['id'] as num).toInt(),
      deezerId: (json['deezer_id'] as num).toInt(),
      videoId: json['video_id'] as String? ?? '',
      status: json['status'] as String? ?? '',
      progress: (json['progress'] as num?)?.round() ?? 0,
      error: json['error'] as String? ?? '',
    );
  }
}

class HealthStatus {
  const HealthStatus({
    this.backend,
    this.authed,
    required this.ytDlp,
    required this.queueDepth,
    required this.cooldownSecs,
  });

  final String? backend;
  final bool? authed;
  final String ytDlp;
  final int queueDepth;
  final int cooldownSecs;

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    return HealthStatus(
      backend: json['backend'] as String?,
      authed: json['authed'] as bool?,
      ytDlp: json['yt_dlp'] as String? ?? '',
      queueDepth: (json['queue_depth'] as num?)?.toInt() ?? 0,
      cooldownSecs: (json['cooldown_secs'] as num?)?.toInt() ?? 0,
    );
  }
}

class JsRuntimeInfo {
  const JsRuntimeInfo({
    required this.name,
    required this.version,
    required this.supported,
    required this.path,
  });

  final String name;
  final String version;
  final bool supported;
  final String path;

  factory JsRuntimeInfo.fromJson(Map<String, dynamic> json) {
    return JsRuntimeInfo(
      name: json['name'] as String? ?? '',
      version: json['version'] as String? ?? '',
      supported: json['supported'] as bool? ?? false,
      path: json['path'] as String? ?? '',
    );
  }
}

class DownloaderStatus {
  const DownloaderStatus({
    this.backend,
    required this.binarySource,
    required this.path,
    required this.version,
    this.latestKnownVersion,
    required this.updateAvailable,
    required this.lastCheckAt,
    this.lastUpdateAt,
    required this.health,
    required this.lastError,
    this.updateOutcome,
    this.ffmpeg,
    required this.jsRuntimes,
    this.jsRuntimeInUse,
    required this.jsRuntimeSetting,
    this.ejsAvailable,
    required this.ejsNote,
  });

  final String? backend;
  final String binarySource;
  final String path;
  final String version;
  final String? latestKnownVersion;
  final bool updateAvailable;
  final int lastCheckAt;
  final int? lastUpdateAt;
  final String health;
  final String lastError;
  final String? updateOutcome;
  final String? ffmpeg;
  final List<JsRuntimeInfo> jsRuntimes;
  final String? jsRuntimeInUse;
  final String jsRuntimeSetting;
  final bool? ejsAvailable;
  final String ejsNote;

  factory DownloaderStatus.fromJson(Map<String, dynamic> json) {
    final runtimesRaw = json['js_runtimes'];
    final runtimes = runtimesRaw is List
        ? runtimesRaw
            .whereType<Map<String, dynamic>>()
            .map(JsRuntimeInfo.fromJson)
            .toList()
        : const <JsRuntimeInfo>[];
    return DownloaderStatus(
      backend: json['backend'] as String?,
      binarySource: json['binary_source'] as String? ?? '',
      path: json['path'] as String? ?? '',
      version: json['version'] as String? ?? '',
      latestKnownVersion: json['latest_known_version'] as String?,
      updateAvailable: json['update_available'] as bool? ?? false,
      lastCheckAt: (json['last_check_at'] as num?)?.toInt() ?? 0,
      lastUpdateAt: (json['last_update_at'] as num?)?.toInt(),
      health: json['health'] as String? ?? 'unknown',
      lastError: json['last_error'] as String? ?? '',
      updateOutcome: json['update_outcome'] as String?,
      ffmpeg: json['ffmpeg'] as String?,
      jsRuntimes: runtimes,
      jsRuntimeInUse: json['js_runtime_in_use'] as String?,
      jsRuntimeSetting: json['js_runtime_setting'] as String? ?? 'auto',
      ejsAvailable: json['ejs_available'] as bool?,
      ejsNote: json['ejs_note'] as String? ?? '',
    );
  }
}

class LyricLine {
  const LyricLine({required this.ms, required this.text});

  final int ms;
  final String text;

  factory LyricLine.fromJson(Map<String, dynamic> json) {
    return LyricLine(
      ms: (json['ms'] as num).toInt(),
      text: json['text'] as String? ?? '',
    );
  }
}

class LyricsResponse {
  const LyricsResponse({
    this.synced,
    this.plain,
    required this.instrumental,
    required this.offsetMs,
    this.fromCache = false,
  });

  final List<LyricLine>? synced;
  final String? plain;
  final bool instrumental;
  final int offsetMs;
  final bool fromCache;

  factory LyricsResponse.fromJson(Map<String, dynamic> json) {
    final syncedRaw = json['synced'];
    final synced = syncedRaw is List
        ? syncedRaw
            .whereType<Map<String, dynamic>>()
            .map(LyricLine.fromJson)
            .toList()
        : null;
    return LyricsResponse(
      synced: synced,
      plain: json['plain'] as String?,
      instrumental: json['instrumental'] as bool? ?? false,
      offsetMs: (json['offset_ms'] as num?)?.toInt() ?? 0,
      fromCache: json['from_cache'] as bool? ?? false,
    );
  }
}

/// Curated mood / genre chip for the redesigned Homepage.
class GenreChip {
  const GenreChip({
    required this.id,
    required this.label,
    required this.fallbackQuery,
  });

  final int id;
  final String label;
  final String fallbackQuery;
}

const List<GenreChip> kHomeGenres = [
  GenreChip(id: 0, label: 'All', fallbackQuery: 'top hits'),
  GenreChip(id: 2, label: 'Afrobeats', fallbackQuery: 'afrobeats'),
  GenreChip(id: 116, label: 'Hip-Hop', fallbackQuery: 'hip hop'),
  GenreChip(id: 132, label: 'Pop', fallbackQuery: 'pop hits'),
  GenreChip(id: 165, label: 'R&B', fallbackQuery: 'r&b soul'),
  GenreChip(id: 113, label: 'Electronic', fallbackQuery: 'electronic dance'),
  GenreChip(id: 152, label: 'Rock', fallbackQuery: 'rock'),
  GenreChip(id: 129, label: 'Chill & Jazz', fallbackQuery: 'chill lofi'),
];

/// Featured/curated playlist from Deezer's public catalog.
class CuratedPlaylist {
  const CuratedPlaylist({
    required this.id,
    required this.title,
    required this.creator,
    required this.coverUrl,
    required this.trackCount,
  });

  final int id;
  final String title;
  final String creator;
  final String coverUrl;
  final int trackCount;
}

/// Offline custom playlist stored in local SQLite.
class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    this.description = '',
    required this.trackCount,
    this.covers = const [],
    this.updatedAt = 0,
    this.sourceUrl = '',
    this.sourcePlatform = '',
  });

  final int id;
  final String name;
  final String description;
  final int trackCount;
  final List<String> covers;
  final int updatedAt;
  final String sourceUrl;
  final String sourcePlatform;

  bool get canAutoSync => sourceUrl.trim().isNotEmpty;
}

/// Deezer artist summary for search results and artist detail screens.
class ArtistSummary {
  const ArtistSummary({
    required this.id,
    required this.name,
    required this.pictureUrl,
    this.fans = 0,
    this.albumCount = 0,
  });

  final int id;
  final String name;
  final String pictureUrl;
  final int fans;
  final int albumCount;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'pictureUrl': pictureUrl,
        'fans': fans,
        'albumCount': albumCount,
      };

  static ArtistSummary fromJson(Map<String, dynamic> json) => ArtistSummary(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] as String?) ?? '',
        pictureUrl: (json['pictureUrl'] as String?) ?? '',
        fans: (json['fans'] as num?)?.toInt() ?? 0,
        albumCount: (json['albumCount'] as num?)?.toInt() ?? 0,
      );
}

/// Deezer album summary for search results and album detail screens.
class AlbumSummary {
  const AlbumSummary({
    required this.id,
    required this.title,
    required this.artist,
    this.artistId,
    required this.coverUrl,
    this.trackCount = 0,
    this.releaseDate = '',
  });

  final int id;
  final String title;
  final String artist;
  final int? artistId;
  final String coverUrl;
  final int trackCount;
  final String releaseDate;
}
