import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class StorageBreakdown {
  const StorageBreakdown({
    required this.audioBytes,
    required this.audioCount,
    required this.coverBytes,
    required this.databaseBytes,
    required this.cacheBytes,
  });

  final int audioBytes;
  final int audioCount;
  final int coverBytes;
  final int databaseBytes;
  final int cacheBytes;

  int get totalBytes => audioBytes + coverBytes + databaseBytes + cacheBytes;
}

/// Inspects on-device disk usage for Songnest's offline music, cover art,
/// SQLite database, and image cache, and safely clears caches without deleting
/// downloaded songs.
class StorageManager {
  Future<StorageBreakdown> inspect() async {
    final docs = await getApplicationDocumentsDirectory();
    final cache = await getTemporaryDirectory();

    final musicStats = await _dirStats(Directory(p.join(docs.path, 'music')));
    final coverStats = await _dirStats(Directory(p.join(docs.path, 'covers')));
    final cacheStats = await _dirStats(cache);

    var dbBytes = 0;
    final dbFile = File(p.join(docs.path, 'songnest_local.db'));
    if (await dbFile.exists()) {
      dbBytes = await dbFile.length();
    }

    return StorageBreakdown(
      audioBytes: musicStats.bytes,
      audioCount: musicStats.files,
      coverBytes: coverStats.bytes,
      databaseBytes: dbBytes,
      cacheBytes: cacheStats.bytes,
    );
  }

  /// Clears temporary image/HTTP caches without touching downloaded audio or SQLite.
  Future<int> clearTemporaryCache() async {
    final cache = await getTemporaryDirectory();
    if (!await cache.exists()) return 0;
    var freed = 0;
    await for (final entity in cache.list(followLinks: false)) {
      try {
        if (entity is File) {
          freed += await entity.length();
          await entity.delete();
        } else if (entity is Directory) {
          final st = await _dirStats(entity);
          freed += st.bytes;
          await entity.delete(recursive: true);
        }
      } catch (_) {
        // Ignore locked temp files.
      }
    }
    return freed;
  }

  static Future<({int bytes, int files})> _dirStats(Directory dir) async {
    if (!await dir.exists()) return (bytes: 0, files: 0);
    var bytes = 0;
    var files = 0;
    try {
      await for (final entity
          in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            bytes += await entity.length();
            files++;
          } catch (_) {}
        }
      }
    } catch (_) {}
    return (bytes: bytes, files: files);
  }

  static String formatSize(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
