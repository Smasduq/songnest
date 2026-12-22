import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../core/api/music_backend.dart';
import '../../core/native/android_installer_channel.dart';
import '../../core/theme/songnest_theme.dart';
import 'updates_service.dart';

enum _UpdateCheckStatus { checking, current, available, failed, none }

/// App updates page mirroring `web/src/pages/update.tsx` with Android
/// in-place `PackageInstaller.Session` updates & browser fallback.
class UpdatesScreen extends ConsumerStatefulWidget {
  const UpdatesScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
  });

  final double topInset;
  final double bottomInset;

  @override
  ConsumerState<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends ConsumerState<UpdatesScreen>
    with WidgetsBindingObserver {
  final AndroidInstallerChannel _installer = AndroidInstallerChannel();
  StreamSubscription<InstallOutcome>? _outcomeSub;

  _UpdateCheckStatus _status = _UpdateCheckStatus.checking;
  String? _currentVersion;
  String? _statusLabel;
  String? _errorMsg;
  AppRelease? _latest;

  InstallCapability _capability = InstallCapability.unavailable;
  bool _working = false;
  bool _awaitingConfirm = false;
  bool _installed = false;
  String? _downloadedName;
  bool _showNotes = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _probeInstaller();
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _outcomeSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check install permission when user returns from Android Settings.
    if (state == AppLifecycleState.resumed) {
      _probeInstaller();
    }
  }

  Future<void> _probeInstaller() async {
    final cap = await _installer.canInstall();
    if (!mounted) return;
    setState(() => _capability = cap);
    if (cap.available && _outcomeSub == null) {
      _outcomeSub = _installer.outcomes.listen((outcome) {
        if (!mounted) return;
        setState(() {
          _awaitingConfirm = false;
          _working = false;
          if (outcome.status == 'installed') {
            _installed = true;
          } else if (outcome.status == 'cancelled') {
            _status = _UpdateCheckStatus.available;
          } else {
            _status = _UpdateCheckStatus.failed;
            _errorMsg =
                outcome.message ?? 'The update could not be installed.';
          }
        });
      });
    }
  }

  Future<void> _check() async {
    setState(() {
      _status = _UpdateCheckStatus.checking;
      _errorMsg = null;
      _latest = null;
      _working = false;
      _awaitingConfirm = false;
      _installed = false;
      _downloadedName = null;
    });

    final svc = UpdatesService(prefs: ref.read(prefsStoreProvider));
    try {
      final results = await Future.wait([
        svc.getCurrentVersion(),
        svc.fetchLatestRelease(),
      ]);
      if (!mounted) return;
      final version = results[0] as String;
      final release = results[1] as AppRelease?;
      setState(() {
        _currentVersion = version;
        _latest = release;
        if (release == null) {
          _status = _UpdateCheckStatus.none;
        } else {
          final cmp = compareReleaseTags(release.tagName, version);
          if (cmp == null || cmp <= 0) {
            _status = _UpdateCheckStatus.current;
            _statusLabel = cmp == null ? release.tagName : version;
          } else {
            _status = _UpdateCheckStatus.available;
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = _UpdateCheckStatus.failed;
        _errorMsg = friendlyNetworkError(e);
      });
    }
  }

  Future<void> _installOrDownload() async {
    final release = _latest;
    if (release == null || _working) return;
    final asset = pickAndroidApk(
      release.assets,
      supportedAbis: _capability.abis,
    );
    if (asset == null) {
      setState(() {
        _status = _UpdateCheckStatus.failed;
        _errorMsg = 'No Android APK found in the latest release.';
      });
      return;
    }

    if (_capability.available) {
      if (_capability.needsPermission) {
        try {
          await _installer.openInstallSettings();
        } catch (_) {
          if (!mounted) return;
          setState(() {
            _status = _UpdateCheckStatus.failed;
            _errorMsg =
                'Allow installing from Songnest in Settings to continue.';
          });
        }
        return;
      }

      setState(() {
        _working = true;
        _downloadedName = null;
        _awaitingConfirm = false;
      });
      try {
        await _installer.install(asset.downloadUrl);
        if (mounted) setState(() => _awaitingConfirm = true);
      } on PlatformException catch (e) {
        if (!mounted) return;
        setState(() {
          _working = false;
          if (e.code == 'NEEDS_PERMISSION') {
            _capability = InstallCapability(
              available: true,
              needsPermission: true,
              abis: _capability.abis,
            );
            _status = _UpdateCheckStatus.failed;
            _errorMsg =
                'Allow installing from Songnest in Settings to continue.';
          } else {
            _status = _UpdateCheckStatus.failed;
            _errorMsg = "Couldn't start the update — try again.";
          }
        });
      }
      return;
    }

    // Fallback: open APK URL in system browser
    setState(() {
      _working = true;
      _downloadedName = null;
    });
    try {
      final ok = await launchUrl(
        Uri.parse(asset.downloadUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (ok) {
        setState(() => _downloadedName = asset.name);
      } else {
        setState(() {
          _status = _UpdateCheckStatus.failed;
          _errorMsg = "Couldn't start the download — try again.";
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = _UpdateCheckStatus.failed;
        _errorMsg = "Couldn't start the download — try again.";
      });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  String _buttonLabel() {
    if (_working) return 'Preparing update…';
    if (_awaitingConfirm) return 'Waiting for confirmation';
    if (_installed) return 'Update installed';
    if (_downloadedName != null) return 'Download started';
    if (_capability.available && _capability.needsPermission) {
      return 'Allow installs';
    }
    return 'Update';
  }

  String _hintText() {
    if (_installed) {
      return 'Update installed. Reopen Songnest to run the new version.';
    }
    if (_awaitingConfirm) {
      return 'Android will ask you to confirm the install — tap Install to finish.';
    }
    if (_capability.available && _capability.needsPermission) {
      return 'Tap to allow Songnest to install updates, then come back and tap Update.';
    }
    if (_capability.available) {
      return 'Updates in place — Android asks you to confirm, and your library and likes stay put.';
    }
    if (_downloadedName != null) {
      return 'Saved to your Downloads. Open it from your notifications or Files app to install.';
    }
    return 'Downloads the new APK — then open it to install.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bestApk = _latest != null
        ? pickAndroidApk(_latest!.assets, supportedAbis: _capability.abis)
        : null;
    final notes = _latest?.body;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        widget.topInset,
        16,
        widget.bottomInset,
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: c.border.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: c.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    alignment: Alignment.center,
                    child: Icon(LucideIcons.rocket, size: 22, color: c.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'App updates',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.3,
                            color: c.foreground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _currentVersion != null
                              ? 'This build: $_currentVersion'
                              : 'Checking this build…',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: c.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              if (_status == _UpdateCheckStatus.checking)
                Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.mutedForeground,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Checking for updates…',
                      style: TextStyle(fontSize: 14, color: c.mutedForeground),
                    ),
                  ],
                ),

              if (_status == _UpdateCheckStatus.failed)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.destructive.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    _errorMsg ?? "Couldn't check for updates.",
                    style: TextStyle(
                      fontSize: 13.5,
                      color: c.destructive,
                    ),
                  ),
                ),

              if (_status == _UpdateCheckStatus.none)
                Text(
                  'No releases published yet. New versions appear here once the first release ships.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: c.mutedForeground,
                  ),
                ),

              if (_status == _UpdateCheckStatus.current)
                Row(
                  children: [
                    Icon(LucideIcons.check, size: 17, color: c.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "You're up to date — ${_statusLabel ?? ''}.",
                        style: TextStyle(
                          fontSize: 14,
                          color: c.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),

              if (_status == _UpdateCheckStatus.available &&
                  _latest != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: c.primary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_latest!.tagName} is available'
                        '${formatReleaseDate(_latest!.publishedAt).isNotEmpty ? ' · ${formatReleaseDate(_latest!.publishedAt)}' : ''}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.foreground,
                        ),
                      ),
                      if (bestApk != null && bestApk.size > 0) ...[
                        const SizedBox(height: 3),
                        Text(
                          '${bestApk.name} (${formatBytes(bestApk.size)})',
                          style: TextStyle(
                            fontSize: 12,
                            color: c.mutedForeground,
                          ),
                        ),
                      ],
                      if (notes != null && notes.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: () =>
                              setState(() => _showNotes = !_showNotes),
                          child: Row(
                            children: [
                              Text(
                                "What's new",
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.foreground,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                _showNotes
                                    ? LucideIcons.chevronUp
                                    : LucideIcons.chevronDown,
                                size: 14,
                                color: c.mutedForeground,
                              ),
                            ],
                          ),
                        ),
                        if (_showNotes) ...[
                          const SizedBox(height: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 200),
                            child: SingleChildScrollView(
                              child: Text(
                                notes.length > 2000
                                    ? notes.substring(0, 2000)
                                    : notes,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.45,
                                  color: c.mutedForeground,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                if (bestApk != null) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed:
                          (_working && !_awaitingConfirm) ? null : _installOrDownload,
                      style: FilledButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: c.primaryForeground,
                        shape: const StadiumBorder(),
                      ),
                      icon: _working
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: c.primaryForeground,
                              ),
                            )
                          : Icon(
                              _downloadedName != null || _installed
                                  ? LucideIcons.check
                                  : LucideIcons.arrowDownToLine,
                              size: 17,
                            ),
                      label: Text(
                        _buttonLabel(),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _hintText(),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: c.mutedForeground,
                    ),
                  ),
                ],
              ],

              const SizedBox(height: 18),
              Divider(color: c.border.withValues(alpha: 0.45), height: 1),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: (_status == _UpdateCheckStatus.checking || _working)
                    ? null
                    : _check,
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.foreground,
                  side: BorderSide(color: c.border.withValues(alpha: 0.6)),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 11,
                  ),
                ),
                icon: const Icon(LucideIcons.refreshCw, size: 15),
                label: const Text('Check again'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
