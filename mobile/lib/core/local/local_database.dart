import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/music_models.dart';

/// Local SQLite database for standalone Android mode, mirroring the schema of
/// `crates/server` (`tracks`, `yt_match`, `liked`, `lyrics`).
class LocalMusicDatabase {
  LocalMusicDatabase({String? dbPathOverride}) : _pathOverride = dbPathOverride;

  final String? _pathOverride;
  Database? _db;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    final String path;
    if (_pathOverride != null) {
      path = _pathOverride;
    } else {
      final dir = await getApplicationDocumentsDirectory();
      path = p.join(dir.path, 'songnest_local.db');
    }
    _db = await openDatabase(
      path,
      version: 5,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS tracks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT NOT NULL DEFAULT '',
            duration INTEGER NOT NULL DEFAULT 0,
            video_id TEXT UNIQUE NOT NULL,
            path TEXT NOT NULL,
            cover_path TEXT NOT NULL DEFAULT '',
            cover_url TEXT NOT NULL DEFAULT '',
            deezer_id INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS yt_match (
            deezer_id INTEGER PRIMARY KEY,
            video_id TEXT NOT NULL,
            score INTEGER NOT NULL DEFAULT 0,
            matched_at INTEGER NOT NULL,
            algo INTEGER NOT NULL DEFAULT 6
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS liked (
            key TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT NOT NULL DEFAULT '',
            cover TEXT NOT NULL DEFAULT '',
            liked_at INTEGER NOT NULL,
            synced_at INTEGER,
            duration INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS lyrics (
            key TEXT PRIMARY KEY,
            lrc TEXT,
            plain TEXT,
            instrumental INTEGER NOT NULL DEFAULT 0,
            fetched_at INTEGER NOT NULL,
            offset_ms INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await _createV2Tables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createV2Tables(db);
        }
        if (oldVersion < 3) {
          await _migrateToV3(db);
        }
        if (oldVersion < 4) {
          await _migrateToV4(db);
        }
        if (oldVersion < 5) {
          await _migrateToV5(db);
        }
      },
    );
    return _db!;
  }

  Future<void> _migrateToV4(Database db) async {
    try {
      await db.execute(
        "ALTER TABLE liked ADD COLUMN synced_at INTEGER",
      );
    } catch (_) {}
  }

  Future<void> _migrateToV5(Database db) async {
    try {
      await db.execute(
        "ALTER TABLE liked ADD COLUMN duration INTEGER NOT NULL DEFAULT 0",
      );
    } catch (_) {}
  }

  Future<void> _migrateToV3(Database db) async {
    try {
      await db.execute(
        "ALTER TABLE playlists ADD COLUMN source_url TEXT NOT NULL DEFAULT ''",
      );
    } catch (_) {}
    try {
      await db.execute(
        "ALTER TABLE playlists ADD COLUMN source_platform TEXT NOT NULL DEFAULT ''",
      );
    } catch (_) {}
  }

  Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playlists (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        source_url TEXT NOT NULL DEFAULT '',
        source_platform TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playlist_tracks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        playlist_id INTEGER NOT NULL,
        position INTEGER NOT NULL,
        song_id TEXT NOT NULL,
        deezer_id INTEGER NOT NULL DEFAULT 0,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL DEFAULT '',
        duration INTEGER NOT NULL DEFAULT 0,
        cover_url TEXT NOT NULL DEFAULT '',
        added_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS play_history (
        song_id TEXT PRIMARY KEY,
        deezer_id INTEGER NOT NULL DEFAULT 0,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL DEFAULT '',
        duration INTEGER NOT NULL DEFAULT 0,
        cover_url TEXT NOT NULL DEFAULT '',
        played_at INTEGER NOT NULL
      )
    ''');
  }

  // --- Tracks ---

  Future<List<Song>> getLibraryTracks() async {
    final db = await database;
    final rows = await db.query('tracks', orderBy: 'id ASC');
    return rows.map(_rowToSong).toList();
  }

  Future<Song?> getTrackByDeezerId(int dz) async {
    final db = await database;
    final rows = await db.query(
      'tracks',
      where: 'deezer_id = ?',
      whereArgs: [dz],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _rowToSong(rows.first);
  }

  Future<Map<String, Object?>?> getTrackRawById(int id) async {
    final db = await database;
    final rows = await db.query('tracks', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<int> upsertTrack({
    required String title,
    required String artist,
    required String album,
    required int duration,
    required String videoId,
    required String filePath,
    required String coverPath,
    required String coverUrl,
    required int deezerId,
  }) async {
    final db = await database;
    final existing = await db.query(
      'tracks',
      columns: ['id'],
      where: 'video_id = ?',
      whereArgs: [videoId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final id = (existing.first['id'] as num).toInt();
      await db.update(
        'tracks',
        {
          'title': title,
          'artist': artist,
          'album': album,
          'duration': duration,
          'path': filePath,
          'cover_path': coverPath,
          'cover_url': coverUrl,
          'deezer_id': deezerId,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      return id;
    }
    return db.insert('tracks', {
      'title': title,
      'artist': artist,
      'album': album,
      'duration': duration,
      'video_id': videoId,
      'path': filePath,
      'cover_path': coverPath,
      'cover_url': coverUrl,
      'deezer_id': deezerId,
    });
  }

  Future<void> deleteTrackRow(int id, {int? deezerId}) async {
    final db = await database;
    await db.delete('tracks', where: 'id = ?', whereArgs: [id]);
    await db.delete('liked', where: 'key = ?', whereArgs: ['db:$id']);
    if (deezerId != null && deezerId != 0) {
      await db.delete('yt_match', where: 'deezer_id = ?', whereArgs: [deezerId]);
    }
  }

  Song _rowToSong(Map<String, Object?> r) {
    final id = (r['id'] as num).toInt();
    final path = r['path'] as String? ?? '';
    final coverPath = r['cover_path'] as String? ?? '';
    final coverUrl = r['cover_url'] as String? ?? '';
    final dz = (r['deezer_id'] as num?)?.toInt() ?? 0;
    return Song(
      id: 'db-$id',
      title: r['title'] as String? ?? '',
      artist: r['artist'] as String? ?? '',
      album: r['album'] as String? ?? '',
      duration: (r['duration'] as num?)?.toInt() ?? 0,
      coverUrl: coverPath.isNotEmpty ? 'file://$coverPath' : coverUrl,
      streamUrl: path.isNotEmpty ? 'file://$path' : '',
      deezerId: dz != 0 ? dz : null,
    );
  }

  // --- YouTube Match Cache ---

  Future<String?> getCachedMatch(int deezerId, {int minAlgo = 6}) async {
    final db = await database;
    final rows = await db.query(
      'yt_match',
      columns: ['video_id'],
      where: 'deezer_id = ? AND algo >= ?',
      whereArgs: [deezerId, minAlgo],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['video_id'] as String?;
  }

  Future<void> saveMatch(int deezerId, String videoId, int score,
      {int algo = 6}) async {
    final db = await database;
    await db.insert(
      'yt_match',
      {
        'deezer_id': deezerId,
        'video_id': videoId,
        'score': score,
        'matched_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'algo': algo,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteMatch(int deezerId) async {
    final db = await database;
    await db.delete(
      'yt_match',
      where: 'deezer_id = ?',
      whereArgs: [deezerId],
    );
  }

  Future<void> clearMatchCache() async {
    final db = await database;
    await db.delete('yt_match');
  }

  // --- Likes ---

  Future<List<LikedRow>> getLikedRows() async {
    final db = await database;
    final rows = await db.query('liked', orderBy: 'liked_at DESC');
    return rows
        .map(
          (r) => LikedRow(
            key: r['key'] as String? ?? '',
            title: r['title'] as String? ?? '',
            artist: r['artist'] as String? ?? '',
            album: r['album'] as String? ?? '',
            cover: r['cover'] as String? ?? '',
            duration: (r['duration'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
  }

  Future<void> upsertLike({
    required String key,
    required String title,
    required String artist,
    required String album,
    required String cover,
    int duration = 0,
  }) async {
    final db = await database;
    await db.insert(
      'liked',
      {
        'key': key,
        'title': title,
        'artist': artist,
        'album': album,
        'cover': cover,
        'liked_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'synced_at': null,
        'duration': duration,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteLike(String key) async {
    final db = await database;
    await db.delete('liked', where: 'key = ?', whereArgs: [key]);
  }

  // --- Sync Helpers ---

  Future<List<Map<String, Object?>>> getUnsyncedLikes() async {
    final db = await database;
    return db.query(
      'liked',
      where: 'synced_at IS NULL OR synced_at = -1',
    );
  }

  Future<void> markLikeSynced(String key) async {
    final db = await database;
    await db.update(
      'liked',
      {'synced_at': DateTime.now().millisecondsSinceEpoch ~/ 1000},
      where: 'key = ?',
      whereArgs: [key],
    );
  }

  Future<void> markLikeDeletedForSync(String key, {
    required String title,
    required String artist,
    required String album,
    required String cover,
    int duration = 0,
  }) async {
    final db = await database;
    await db.insert(
      'liked',
      {
        'key': key,
        'title': title,
        'artist': artist,
        'album': album,
        'cover': cover,
        'liked_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'synced_at': -1,
        'duration': duration,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertLikeFromSync({
    required String key,
    required String title,
    required String artist,
    required String album,
    required String cover,
    required bool liked,
    required String updatedAt,
    int duration = 0,
  }) async {
    final db = await database;
    int epoch;
    try {
      epoch = DateTime.parse(updatedAt).millisecondsSinceEpoch ~/ 1000;
    } catch (_) {
      epoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    }

    if (liked) {
      await db.insert(
        'liked',
        {
          'key': key,
          'title': title,
          'artist': artist,
          'album': album,
          'cover': cover,
          'liked_at': epoch,
          'synced_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
          'duration': duration,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } else {
      await db.delete('liked', where: 'key = ?', whereArgs: [key]);
    }
  }

  // --- Lyrics ---

  Future<({String? lrc, String? plain, bool instrumental, int offsetMs})?>
      getCachedLyrics(String key) async {
    final db = await database;
    final rows = await db.query(
      'lyrics',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    final lrc = r['lrc'] as String?;
    final plain = r['plain'] as String?;
    final inst = (r['instrumental'] as num?)?.toInt() == 1;
    final offset = (r['offset_ms'] as num?)?.toInt() ?? 0;
    if (!inst &&
        (lrc == null || lrc.trim().isEmpty) &&
        (plain == null || plain.trim().isEmpty)) {
      return null;
    }
    return (lrc: lrc, plain: plain, instrumental: inst, offsetMs: offset);
  }

  Future<void> saveLyrics({
    required String key,
    String? lrc,
    String? plain,
    required bool instrumental,
  }) async {
    final db = await database;
    final existing = await db.query(
      'lyrics',
      columns: ['offset_ms'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    final preservedOffset =
        existing.isNotEmpty ? (existing.first['offset_ms'] as num?)?.toInt() ?? 0 : 0;
    await db.insert(
      'lyrics',
      {
        'key': key,
        'lrc': lrc,
        'plain': plain,
        'instrumental': instrumental ? 1 : 0,
        'fetched_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'offset_ms': preservedOffset,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteLyrics(String key) async {
    final db = await database;
    await db.delete('lyrics', where: 'key = ?', whereArgs: [key]);
  }

  Future<int> setLyricOffset(String key, int offsetMs) async {
    final clamped = offsetMs.clamp(-5000, 5000);
    final db = await database;
    final updated = await db.update(
      'lyrics',
      {'offset_ms': clamped},
      where: 'key = ?',
      whereArgs: [key],
    );
    if (updated == 0) {
      await db.insert(
        'lyrics',
        {
          'key': key,
          'lrc': null,
          'plain': null,
          'instrumental': 0,
          'fetched_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
          'offset_ms': clamped,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    return clamped;
  }

  // --- Custom Offline Playlists ---

  Future<List<UserPlaylist>> getPlaylists() async {
    final db = await database;
    final rows = await db.query('playlists', orderBy: 'updated_at DESC, id DESC');
    final out = <UserPlaylist>[];
    for (final r in rows) {
      final id = (r['id'] as num).toInt();
      final count = Sqflite.firstIntValue(
            await db.rawQuery(
              'SELECT COUNT(*) FROM playlist_tracks WHERE playlist_id = ?',
              [id],
            ),
          ) ??
          0;
      final coverRows = await db.query(
        'playlist_tracks',
        columns: ['cover_url'],
        where: 'playlist_id = ? AND cover_url != ?',
        whereArgs: [id, ''],
        orderBy: 'position ASC, id ASC',
        limit: 4,
      );
      final covers = coverRows
          .map((c) => (c['cover_url'] as String? ?? '').trim())
          .where((u) => u.isNotEmpty)
          .toList();
      out.add(
        UserPlaylist(
          id: id,
          name: r['name'] as String? ?? 'Playlist',
          description: r['description'] as String? ?? '',
          trackCount: count,
          covers: covers,
          updatedAt: (r['updated_at'] as num?)?.toInt() ?? 0,
          sourceUrl: r['source_url'] as String? ?? '',
          sourcePlatform: r['source_platform'] as String? ?? '',
        ),
      );
    }
    return out;
  }

  Future<int> createPlaylist(
    String name, {
    String description = '',
    String sourceUrl = '',
    String sourcePlatform = '',
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return db.insert('playlists', {
      'name': name.trim(),
      'description': description.trim(),
      'created_at': now,
      'updated_at': now,
      'source_url': sourceUrl.trim(),
      'source_platform': sourcePlatform.trim(),
    });
  }

  Future<void> updatePlaylistSource(
    int playlistId, {
    required String sourceUrl,
    required String sourcePlatform,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.update(
      'playlists',
      {
        'source_url': sourceUrl.trim(),
        'source_platform': sourcePlatform.trim(),
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  Future<void> renamePlaylist(int playlistId, String name) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.update(
      'playlists',
      {'name': name.trim(), 'updated_at': now},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  Future<void> deletePlaylist(int playlistId) async {
    final db = await database;
    await db.delete(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
    );
    await db.delete('playlists', where: 'id = ?', whereArgs: [playlistId]);
  }

  Future<List<Song>> getPlaylistTracks(
    int playlistId, {
    List<Song> library = const [],
  }) async {
    final db = await database;
    final rows = await db.query(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
      orderBy: 'position ASC, id ASC',
    );
    return rows.map((r) {
      final songId = r['song_id'] as String? ?? '';
      final dz = (r['deezer_id'] as num?)?.toInt() ?? 0;
      for (final lib in library) {
        if (lib.id == songId || (dz != 0 && lib.deezerId == dz)) {
          return lib;
        }
      }
      return Song(
        id: songId.isNotEmpty ? songId : (dz != 0 ? 'dz-$dz' : 'pl-${r['id']}'),
        title: r['title'] as String? ?? '',
        artist: r['artist'] as String? ?? '',
        album: r['album'] as String? ?? '',
        duration: (r['duration'] as num?)?.toInt() ?? 0,
        coverUrl: r['cover_url'] as String? ?? '',
        streamUrl: '',
        deezerId: dz != 0 ? dz : null,
      );
    }).toList();
  }

  Future<bool> addTrackToPlaylist(int playlistId, Song song) async {
    final db = await database;
    final existing = await db.query(
      'playlist_tracks',
      columns: ['id'],
      where: 'playlist_id = ? AND song_id = ?',
      whereArgs: [playlistId, song.id],
      limit: 1,
    );
    if (existing.isNotEmpty) return false;
    final maxPos = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COALESCE(MAX(position), -1) FROM playlist_tracks WHERE playlist_id = ?',
            [playlistId],
          ),
        ) ??
        -1;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.insert('playlist_tracks', {
      'playlist_id': playlistId,
      'position': maxPos + 1,
      'song_id': song.id,
      'deezer_id': song.deezerId ?? 0,
      'title': song.title,
      'artist': song.artist,
      'album': song.album,
      'duration': song.duration,
      'cover_url': song.coverUrl,
      'added_at': now,
    });
    await db.update(
      'playlists',
      {'updated_at': now},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
    return true;
  }

  Future<void> removeTrackFromPlaylist(int playlistId, String songId) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.delete(
      'playlist_tracks',
      where: 'playlist_id = ? AND song_id = ?',
      whereArgs: [playlistId, songId],
    );
    await db.update(
      'playlists',
      {'updated_at': now},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  Future<void> reorderPlaylistTracks(
    int playlistId,
    List<String> orderedSongIds,
  ) async {
    final db = await database;
    final batch = db.batch();
    for (var i = 0; i < orderedSongIds.length; i++) {
      batch.update(
        'playlist_tracks',
        {'position': i},
        where: 'playlist_id = ? AND song_id = ?',
        whereArgs: [playlistId, orderedSongIds[i]],
      );
    }
    await batch.commit(noResult: true);
  }

  // --- Play History (Recently Played) ---

  Future<void> recordPlayHistory(Song song) async {
    if (song.id.isEmpty || song.title.isEmpty) return;
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.insert(
      'play_history',
      {
        'song_id': song.id,
        'deezer_id': song.deezerId ?? 0,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'duration': song.duration,
        'cover_url': song.coverUrl,
        'played_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Song>> getPlayHistory({
    int limit = 15,
    List<Song> library = const [],
  }) async {
    final db = await database;
    final rows = await db.query(
      'play_history',
      orderBy: 'played_at DESC',
      limit: limit,
    );
    return rows.map((r) {
      final songId = r['song_id'] as String? ?? '';
      final dz = (r['deezer_id'] as num?)?.toInt() ?? 0;
      for (final lib in library) {
        if (lib.id == songId || (dz != 0 && lib.deezerId == dz)) {
          return lib;
        }
      }
      return Song(
        id: songId,
        title: r['title'] as String? ?? '',
        artist: r['artist'] as String? ?? '',
        album: r['album'] as String? ?? '',
        duration: (r['duration'] as num?)?.toInt() ?? 0,
        coverUrl: r['cover_url'] as String? ?? '',
        streamUrl: '',
        deezerId: dz != 0 ? dz : null,
      );
    }).toList();
  }

  // --- Backup & Restore Helpers ---

  Future<List<Map<String, Object?>>> getAllLikedRaw() async {
    final db = await database;
    return db.query('liked', orderBy: 'liked_at DESC');
  }

  Future<List<Map<String, Object?>>> getAllLyricsOffsetsRaw() async {
    final db = await database;
    return db.query(
      'lyrics',
      columns: ['key', 'offset_ms'],
      where: 'offset_ms != 0',
    );
  }

  Future<List<Map<String, Object?>>> getAllPlayHistoryRaw({int limit = 200}) async {
    final db = await database;
    return db.query('play_history', orderBy: 'played_at DESC', limit: limit);
  }

  Future<void> restoreLikedRow(Map<String, Object?> row) async {
    final db = await database;
    await db.insert(
      'liked',
      {
        'key': row['key']?.toString() ?? '',
        'title': row['title']?.toString() ?? '',
        'artist': row['artist']?.toString() ?? '',
        'album': row['album']?.toString() ?? '',
        'cover': row['cover']?.toString() ?? '',
        'liked_at': (row['liked_at'] as num?)?.toInt() ??
            (DateTime.now().millisecondsSinceEpoch ~/ 1000),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> restorePlayHistoryRow(Map<String, Object?> row) async {
    final db = await database;
    final songId = row['song_id']?.toString() ?? '';
    if (songId.isEmpty) return;
    await db.insert(
      'play_history',
      {
        'song_id': songId,
        'deezer_id': (row['deezer_id'] as num?)?.toInt() ?? 0,
        'title': row['title']?.toString() ?? '',
        'artist': row['artist']?.toString() ?? '',
        'album': row['album']?.toString() ?? '',
        'duration': (row['duration'] as num?)?.toInt() ?? 0,
        'cover_url': row['cover_url']?.toString() ?? '',
        'played_at': (row['played_at'] as num?)?.toInt() ??
            (DateTime.now().millisecondsSinceEpoch ~/ 1000),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearUserTablesForReplace() async {
    final db = await database;
    await db.delete('playlist_tracks');
    await db.delete('playlists');
    await db.delete('liked');
    await db.delete('play_history');
  }

  Future<({int tracks, int liked, int lyrics, int matches})> stats() async {
    final db = await database;
    final t = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM tracks')) ??
        0;
    final l = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM liked')) ??
        0;
    final ly = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM lyrics')) ??
        0;
    final m = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM yt_match')) ??
        0;
    return (tracks: t, liked: l, lyrics: ly, matches: m);
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
