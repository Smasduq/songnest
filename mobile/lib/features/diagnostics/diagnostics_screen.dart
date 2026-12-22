import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton_card.dart';

const List<String> _kRuntimeOptions = ['auto', 'deno', 'node', 'bun', 'quickjs'];

/// Downloader & Engine Diagnostics screen.
/// - In Standalone (On-Device) mode: displays local engine status, SQLite
///   storage stats, and a Clear Match Cache action.
/// - In Custom Server mode: mirrors `web/src/components/diagnostics.tsx`
///   with yt-dlp health, JS runtime selector, and YouTube cookies editor.
class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
  });

  final double topInset;
  final double bottomInset;

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  DownloaderStatus? _status;
  ({int tracks, int liked, int lyrics, int matches})? _localStats;
  bool _busy = false;
  String? _error;
  bool? _cookiesPresent;
  bool _cookiesBusy = false;
  final TextEditingController _cookiesCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _refresh();
    _refreshCookies();
  }

  @override
  void dispose() {
    _cookiesCtrl.dispose();
    super.dispose();
  }

  String _sanitize(Object e) {
    final customUrl = ref.read(backendModeProvider) == BackendMode.customServer
        ? ref.read(prefsStoreProvider).getMusicServerUrl()
        : null;
    return friendlyNetworkError(e, customServerUrl: customUrl);
  }

  Future<void> _refresh() async {
    try {
      final mode = ref.read(backendModeProvider);
      final s = await ref.read(musicApiProvider).fetchDownloader();
      ({int tracks, int liked, int lyrics, int matches})? stats;
      if (mode == BackendMode.standalone) {
        stats = await ref.read(localMusicBackendProvider).databaseStats();
      }
      if (!mounted) return;
      setState(() {
        _status = s;
        _localStats = stats;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _sanitize(e));
    }
  }

  Future<void> _refreshCookies() async {
    if (ref.read(backendModeProvider) != BackendMode.customServer) return;
    try {
      final present = await ref.read(musicApiProvider).fetchCookiesStatus();
      if (!mounted) return;
      setState(() => _cookiesPresent = present);
    } catch (_) {
      if (!mounted) return;
      setState(() => _cookiesPresent = null);
    }
  }

  Future<void> _clearMatchCache() async {
    setState(() => _busy = true);
    try {
      await ref.read(localMusicBackendProvider).clearMatchCache();
      await _refresh();
      if (!mounted) return;
      ref.read(toastProvider.notifier).show('Cleared YouTube match cache');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _sanitize(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recheck() async {
    setState(() => _busy = true);
    try {
      final s = await ref.read(musicApiProvider).postDownloaderRecheck();
      if (!mounted) return;
      setState(() {
        _status = s;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _sanitize(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateDownloader() async {
    setState(() => _busy = true);
    final toast = ref.read(toastProvider.notifier);
    try {
      final next = await ref.read(musicApiProvider).postDownloaderUpdate();
      if (!mounted) return;
      setState(() {
        _status = next;
        _error = null;
      });
      if (next.updateOutcome != null && next.updateOutcome!.isNotEmpty) {
        toast.show(next.updateOutcome!);
      } else if (next.health.toLowerCase() == 'ok') {
        toast.show('Downloader updated');
      } else if (next.lastError.isNotEmpty) {
        toast.show(next.lastError);
      } else {
        toast.show('Update finished — still ${next.health}');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _sanitize(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setRuntime(String setting) async {
    try {
      final next =
          await ref.read(musicApiProvider).postDownloaderRuntime(setting);
      if (!mounted) return;
      setState(() => _status = next);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _sanitize(e));
    }
  }

  Future<void> _saveCookies() async {
    final content = _cookiesCtrl.text.trim();
    if (content.isEmpty) return;
    setState(() => _cookiesBusy = true);
    try {
      await ref.read(musicApiProvider).postCookies(content);
      if (!mounted) return;
      _cookiesCtrl.clear();
      await _refreshCookies();
      ref
          .read(toastProvider.notifier)
          .show('Cookies saved — throttling should ease off');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _sanitize(e));
    } finally {
      if (mounted) setState(() => _cookiesBusy = false);
    }
  }

  Widget _kvRow(BuildContext context, String label, String value) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 13.5, color: c.mutedForeground),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 13.5, color: c.foreground),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final mode = ref.watch(backendModeProvider);
    final isStandalone = mode == BackendMode.standalone;

    if (_error != null && _status == null) {
      return Padding(
        padding: EdgeInsets.only(
          top: widget.topInset,
          bottom: widget.bottomInset,
        ),
        child: OfflineState(
          title: isStandalone ? "You're offline" : "Can't reach custom server",
          detail: _error,
          onRetry: _refresh,
          secondaryLabel: isStandalone ? null : 'Switch to On-Device',
          onSecondary: isStandalone
              ? null
              : () async {
                  await ref
                      .read(backendModeProvider.notifier)
                      .setMode(BackendMode.standalone);
                  await _refresh();
                },
        ),
      );
    }

    if (isStandalone) {
      return ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          widget.topInset,
          16,
          widget.bottomInset,
        ),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Engine diagnostics',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.muted,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'on-device',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
              OutlinedButton(
                onPressed: _busy ? null : _clearMatchCache,
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.foreground,
                  side: BorderSide(color: c.border.withValues(alpha: 0.6)),
                  shape: const StadiumBorder(),
                ),
                child: Text(_busy ? 'Clearing…' : 'Clear match cache'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.border.withValues(alpha: 0.45)),
            ),
            child: Column(
              children: [
                _kvRow(context, 'Mode', 'Standalone (On-Device)'),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(context, 'Health', _status?.health ?? 'ok'),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Catalog & lyrics',
                  'Deezer + LRCLIB (direct)',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Audio stream engine',
                  'youtube_explode_dart (native)',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.border.withValues(alpha: 0.45)),
            ),
            child: Column(
              children: [
                _kvRow(
                  context,
                  'Downloaded tracks',
                  '${_localStats?.tracks ?? 0}',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Liked songs',
                  '${_localStats?.liked ?? 0}',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Cached lyrics',
                  '${_localStats?.lyrics ?? 0}',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Cached track matches',
                  '${_localStats?.matches ?? 0}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Running in On-Device mode requires no external server, JS runtime, or YouTube cookies. Switch to Custom Server in Settings to connect to a LAN songnest serve instance.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: c.mutedForeground,
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        widget.topInset,
        16,
        widget.bottomInset,
      ),
      children: [
        // Header + Check again / Update downloader actions
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Downloader diagnostics',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: c.foreground,
                  ),
                ),
                if (_status?.backend != null &&
                    _status!.backend!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.muted,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _status!.backend!,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : _recheck,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.foreground,
                    side: BorderSide(color: c.border.withValues(alpha: 0.6)),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Check again'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy ? null : _updateDownloader,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.primaryForeground,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(_busy ? 'Updating…' : 'Update downloader'),
                ),
              ],
            ),
          ],
        ),

        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            'Error: $_error',
            style: TextStyle(fontSize: 13, color: c.destructive),
          ),
        ],

        const SizedBox(height: 16),

        if (_status == null) ...[
          const SkeletonCard(),
          const SizedBox(height: 10),
          const SkeletonCard(),
        ] else ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.border.withValues(alpha: 0.45)),
            ),
            child: Column(
              children: [
                _kvRow(
                  context,
                  'Binary',
                  '${_status!.binarySource} (${_status!.path.isEmpty ? '—' : _status!.path})',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Version',
                  _status!.version.isEmpty ? '—' : _status!.version,
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Latest known',
                  _status!.latestKnownVersion ?? 'unknown',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Update available',
                  _status!.updateAvailable ? 'yes' : 'no',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(context, 'Health', _status!.health),
                if (_status!.lastError.isNotEmpty) ...[
                  Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                  _kvRow(context, 'Last error', _status!.lastError),
                ],
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'ffmpeg',
                  _status!.ffmpeg ?? 'not found (needed for some formats)',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'EJS scripts',
                  _status!.ejsAvailable == true
                      ? 'bundled'
                      : _status!.ejsAvailable == false
                          ? 'missing'
                          : 'unknown',
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'EJS note',
                  _status!.ejsNote.isEmpty ? '—' : _status!.ejsNote,
                ),
                Divider(height: 1, color: c.border.withValues(alpha: 0.3)),
                _kvRow(
                  context,
                  'Runtime in use',
                  _status!.jsRuntimeInUse ?? 'none',
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          // JavaScript runtime selector
          Text(
            'JavaScript runtime',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: c.mutedForeground,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in _kRuntimeOptions)
                ChoiceChip(
                  label: Text(opt),
                  selected: _status!.jsRuntimeSetting == opt,
                  onSelected: (_) => _setRuntime(opt),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_status!.jsRuntimes.isEmpty)
            Text(
              'No supported runtime found. Install Deno or Node.js 22+ on your host server.',
              style: TextStyle(fontSize: 12.5, color: c.mutedForeground),
            )
          else
            for (final rt in _status!.jsRuntimes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${rt.name} ${rt.version}',
                      style: TextStyle(fontSize: 13, color: c.foreground),
                    ),
                    Text(
                      '${rt.supported ? 'supported' : 'too old'} · ${rt.path}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),

          const SizedBox(height: 24),

          // YouTube cookies editor
          Text(
            'YouTube cookies',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: c.mutedForeground,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${_cookiesPresent == null ? 'Status unknown.' : _cookiesPresent! ? 'Installed — downloads and streams run authenticated.' : 'Not installed — after a few anonymous fetches the source throttles and downloads stall.'} '
            "Android can't read a desktop browser's cookie store. Export cookies.txt on a computer (browser extension, youtube.com open) and paste a Netscape-format cookie export below.",
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: c.mutedForeground,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _cookiesCtrl,
            maxLines: 5,
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              color: c.foreground,
            ),
            decoration: InputDecoration(
              hintText:
                  '# Netscape HTTP Cookie File\n# https://curl.se/docs/http-cookies.html\n…paste export here…',
              hintStyle: TextStyle(color: c.mutedForeground),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: c.border.withValues(alpha: 0.5)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: c.border.withValues(alpha: 0.5)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: c.primary),
              ),
              contentPadding: const EdgeInsets.all(14),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: _cookiesBusy || _cookiesCtrl.text.trim().isEmpty
                  ? null
                  : _saveCookies,
              style: FilledButton.styleFrom(
                backgroundColor: c.primary,
                foregroundColor: c.primaryForeground,
                shape: const StadiumBorder(),
              ),
              child: Text(_cookiesBusy ? 'Saving…' : 'Save cookies'),
            ),
          ),
        ],
      ],
    );
  }
}
