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
      version: 1,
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
            liked_at INTEGER NOT NULL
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
      },
    );
    return _db!;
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
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteLike(String key) async {
    final db = await database;
    await db.delete('liked', where: 'key = ?', whereArgs: [key]);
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
