import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/storage/prefs_store.dart';

const String kReleaseRepo = 'Icedmist/songnest';
const String kFallbackVersion = '0.5.0';
const Duration kReleaseCacheTtl = Duration(hours: 1);

class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
  });

  final String name;
  final String downloadUrl;
  final int size;

  Map<String, dynamic> toJson() => {
        'name': name,
        'browser_download_url': downloadUrl,
        'size': size,
      };

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) {
    return ReleaseAsset(
      name: json['name'] as String? ?? 'download',
      downloadUrl: json['browser_download_url'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class AppRelease {
  const AppRelease({
    required this.tagName,
    this.name,
    this.publishedAt,
    required this.prerelease,
    this.body,
    required this.htmlUrl,
    required this.assets,
  });

  final String tagName;
  final String? name;
  final String? publishedAt;
  final bool prerelease;
  final String? body;
  final String htmlUrl;
  final List<ReleaseAsset> assets;

  Map<String, dynamic> toJson() => {
        'tag_name': tagName,
        'name': name,
        'published_at': publishedAt,
        'prerelease': prerelease,
        'body': body,
        'html_url': htmlUrl,
        'assets': assets.map((a) => a.toJson()).toList(),
      };

  factory AppRelease.fromJson(Map<String, dynamic> json) {
    final rawAssets = json['assets'];
    final assets = rawAssets is List
        ? rawAssets
            .whereType<Map<String, dynamic>>()
            .map(ReleaseAsset.fromJson)
            .where((a) => a.downloadUrl.isNotEmpty)
            .toList()
        : const <ReleaseAsset>[];
    return AppRelease(
      tagName: json['tag_name'] as String? ?? '',
      name: json['name'] as String?,
      publishedAt: json['published_at'] as String?,
      prerelease: json['prerelease'] == true,
      body: json['body'] as String?,
      htmlUrl: json['html_url'] as String? ??
          'https://github.com/$kReleaseRepo/releases',
      assets: assets,
    );
  }
}

/// Compare semver tags (`>0` when a is newer, `<0` when older, `0` equal,
/// `null` when unparseable). Mirrors `compareTags` in `web/src/lib/updates.ts`.
int? compareReleaseTags(String a, String b) {
  final pa = _parseTag(a);
  final pb = _parseTag(b);
  if (pa == null || pb == null) return null;
  final len = math.max(pa.core.length, pb.core.length);
  for (var i = 0; i < len; i++) {
    final va = i < pa.core.length ? pa.core[i] : 0;
    final vb = i < pb.core.length ? pb.core[i] : 0;
    if (va != vb) return va - vb;
  }
  if (pa.pre == pb.pre) return 0;
  if (pa.pre == null) return 1;
  if (pb.pre == null) return -1;
  return pa.pre!.compareTo(pb.pre!);
}

({List<int> core, String? pre})? _parseTag(String tag) {
  final m = RegExp(r'^v?(\d+(?:\.\d+)*)(?:[-.](.+))?$').firstMatch(tag.trim());
  if (m == null) return null;
  final core = m.group(1)!.split('.').map(int.parse).toList();
  return (core: core, pre: m.group(2));
}

/// Pick the best single-ABI APK for Android using `Build.SUPPORTED_ABIS`.
/// Prefers single-ABI APK (`arm64` / `armv7`) over universal APK.
ReleaseAsset? pickAndroidApk(
  List<ReleaseAsset> assets, {
  List<String> supportedAbis = const [],
}) {
  final apks = assets
      .where((a) => a.name.toLowerCase().endsWith('.apk'))
      .toList();
  if (apks.isEmpty) return null;

  final primaryAbi = supportedAbis.isNotEmpty
      ? supportedAbis.first.toLowerCase()
      : 'arm64-v8a';
  final preferArm64 =
      primaryAbi.contains('arm64') || primaryAbi.contains('aarch64');
  final preferArmv7 =
      primaryAbi.contains('armeabi') || primaryAbi.contains('armv7');

  int score(ReleaseAsset asset) {
    final n = asset.name.toLowerCase();
    final isUniversal = n.contains('universal');
    if (preferArmv7) {
      if (n.contains('armv7') || n.contains('armeabi')) return 0;
      if (isUniversal) return 1;
      return 2;
    }
    if (preferArm64) {
      if (n.contains('arm64') || n.contains('aarch64')) return 0;
      if (isUniversal) return 1;
      return 2;
    }
    return isUniversal ? 0 : 1;
  }

  apks.sort((a, b) {
    final diff = score(a) - score(b);
    return diff != 0 ? diff : a.name.compareTo(b.name);
  });
  return apks.first;
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unit]}';
}

String formatReleaseDate(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final dt = DateTime.tryParse(iso);
  if (dt == null) return '';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
}

class UpdatesService {
  UpdatesService({
    required this.prefs,
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final PrefsStore prefs;
  final http.Client Function() _clientFactory;

  Future<String> getCurrentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) return info.version;
    } catch (_) {
      // Fallback in tests/desktop.
    }
    return kFallbackVersion;
  }

  Future<AppRelease?> fetchLatestRelease() async {
    final cached = _readCache();
    final client = _clientFactory();
    try {
      final res = await client
          .get(
            Uri.parse(
              'https://api.github.com/repos/$kReleaseRepo/releases?per_page=20',
            ),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return _latestOf(cached ?? const []);
      }
      final decoded = jsonDecode(res.body);
      if (decoded is! List) return _latestOf(cached ?? const []);
      final releases = decoded
          .whereType<Map<String, dynamic>>()
          .where((r) => r['draft'] != true)
          .map(AppRelease.fromJson)
          .where((r) => r.tagName.isNotEmpty)
          .toList();
      await _writeCache(releases);
      return _latestOf(releases);
    } catch (_) {
      return _latestOf(cached ?? const []);
    } finally {
      client.close();
    }
  }

  AppRelease? _latestOf(List<AppRelease> releases) {
    if (releases.isEmpty) return null;
    for (final r in releases) {
      if (!r.prerelease) return r;
    }
    return releases.first;
  }

  List<AppRelease>? _readCache() {
    final raw = prefs.getUpdateCacheJson();
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final fetchedAt = (map['fetchedAt'] as num?)?.toInt() ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - fetchedAt >
          kReleaseCacheTtl.inMilliseconds) {
        return null;
      }
      final list = map['releases'];
      if (list is! List) return null;
      return list
          .whereType<Map<String, dynamic>>()
          .map(AppRelease.fromJson)
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(List<AppRelease> releases) async {
    try {
      await prefs.setUpdateCacheJson(
        jsonEncode({
          'fetchedAt': DateTime.now().millisecondsSinceEpoch,
          'releases': releases.map((r) => r.toJson()).toList(),
        }),
      );
    } catch (_) {
      // Best-effort cache.
    }
  }
}
