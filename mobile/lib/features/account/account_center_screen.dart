import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../core/platform/platform_utils.dart';
import '../../app/toast_controller.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/sync/likes_sync_service.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../auth/auth_screen.dart';
import '../library/music_data_controller.dart';
import '../playlists/playlists_controller.dart';
import '../share/share_card_sheet.dart';
import '../widgets/home_widget_controller.dart';
import 'songnest_backup_service.dart';
import 'user_profile.dart';

/// Shared helper to pick a `.songnest` backup file, validate its format +
/// SHA-256 checksum, preview its contents, and seed everything into SQLite &
/// PrefsStore (used from both Account Center and Onboarding Slide 1).
Future<bool> pickAndSeedSongnestBackup(
  BuildContext context,
  WidgetRef ref,
) async {
  try {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select a Songnest Backup (.songnest)',
      type: FileType.any,
    );
    if (picked == null) return false;

    final raw = await picked.xFile.readAsString();

    final parsed = SongnestBackupService.parseAndValidate(raw);
    if (!context.mounted) return false;

    var replaceExisting = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        final s = parsed.summary;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: c.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: Row(
                children: [
                  Icon(Icons.verified_rounded, color: c.primary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Songnest Backup Recognized',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: c.foreground,
                      ),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Profile: ${s.displayName} (${s.handle})',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _BackupSummaryRow(
                    icon: Icons.queue_music_rounded,
                    text:
                        '${s.playlistCount} playlists (${s.playlistTrackCount} tracks)',
                  ),
                  _BackupSummaryRow(
                    icon: Icons.favorite_rounded,
                    text: '${s.likedCount} liked songs',
                  ),
                  _BackupSummaryRow(
                    icon: Icons.history_rounded,
                    text: '${s.historyCount} play history items',
                  ),
                  _BackupSummaryRow(
                    icon: Icons.palette_rounded,
                    text: 'Theme: ${s.paletteLabel} · Font: ${s.fontLabel}',
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      'Replace existing playlists & likes',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: c.foreground,
                      ),
                    ),
                    subtitle: Text(
                      replaceExisting
                          ? 'Clears current local playlists/likes before seeding'
                          : 'Merges backup cleanly with existing local data',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.mutedForeground,
                      ),
                    ),
                    value: replaceExisting,
                    onChanged: (v) => setDialogState(() => replaceExisting = v),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.primaryForeground,
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.restore_rounded, size: 17),
                  label: const Text('Restore & Seed'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true || !context.mounted) return false;

    final report = await SongnestBackupService.seedFromBackup(
      parsed,
      db: ref.read(localDbProvider),
      prefs: ref.read(prefsStoreProvider),
      replaceExisting: replaceExisting,
    );

    // Immediately hydrate all live Riverpod providers from the seeded store.
    ref.read(userProfileProvider.notifier).reloadFromPrefs();
    final prefs = ref.read(prefsStoreProvider);
    await ref.read(themeModeProvider.notifier).setThemeMode(prefs.getThemeMode());
    await ref.read(amoledModeProvider.notifier).setEnabled(prefs.getAmoledMode());
    await ref.read(themePaletteProvider.notifier).setPalette(prefs.getPalette());
    await ref.read(fontFamilyProvider.notifier).setFont(prefs.getFont());
    await ref
        .read(hideLyricsSyncControlsProvider.notifier)
        .setHidden(prefs.getHideLyricsSyncControls());
    await ref
        .read(onboardingCompletedProvider.notifier)
        .setCompleted(true);
    ref.invalidate(homeWidgetConfigProvider);
    await ref.read(musicDataProvider.notifier).loadAll();
    await ref.read(playlistsProvider.notifier).refreshLocalData();

    ref.read(toastProvider.notifier).show(
          'Welcome back, ${report.profileName}! Seeded ${report.playlistsSeeded} playlists & ${report.likedSeeded} liked songs.',
        );
    return true;
  } catch (e) {
    final msg = e.toString().replaceFirst('FormatException: ', '');
    ref.read(toastProvider.notifier).show(msg);
    return false;
  }
}

/// Local-first Account Center: edit profile, share Profile PNG card,
/// export `.songnest` backup, and seed offline data after a fresh reinstall.
class AccountCenterScreen extends ConsumerStatefulWidget {
  const AccountCenterScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onOpenGuide,
    required this.onReplayOnboarding,
  });

  final double topInset;
  final double bottomInset;
  final VoidCallback onOpenGuide;
  final VoidCallback onReplayOnboarding;

  @override
  ConsumerState<AccountCenterScreen> createState() =>
      _AccountCenterScreenState();
}

class _AccountCenterScreenState extends ConsumerState<AccountCenterScreen> {
  bool _exporting = false;
  bool _importing = false;
  String? _lastBackupPath;

  static const _avatarColors = [
    Color(0xFF1ED760),
    Color(0xFF6366F1),
    Color(0xFFE11D48),
    Color(0xFFEAB308),
    Color(0xFF14B8A6),
    Color(0xFFA855F7),
    Color(0xFFFF6B4A),
    Color(0xFF38BDF8),
  ];

  Future<void> _editProfile(UserProfile current) async {
    final nameCtrl = TextEditingController(text: current.displayName);
    final handleCtrl = TextEditingController(text: current.handle);
    final bioCtrl = TextEditingController(text: current.bio);
    var colorVal = current.avatarColorValue;
    var avatarBase64 = current.avatarBase64;

    final saved = await showLiquidGlassModalSheet<UserProfile>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      borderRadius: 26,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final c = sheetCtx.colors;
            final bottom = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            Uint8List? previewBytes;
            if (avatarBase64.isNotEmpty) {
              try {
                previewBytes = base64Decode(avatarBase64);
              } catch (_) {}
            }
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottom),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: c.border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Edit Profile',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: c.foreground,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: Color(colorVal),
                            shape: BoxShape.circle,
                          ),
                          clipBehavior: Clip.antiAlias,
                          alignment: Alignment.center,
                          child: previewBytes != null
                              ? Image.memory(
                                  previewBytes,
                                  width: 64,
                                  height: 64,
                                  fit: BoxFit.cover,
                                )
                              : Text(
                                  current.initials,
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.black,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final picked = await FilePicker.pickFile(
                                    dialogTitle: 'Pick profile picture',
                                    type: FileType.image,
                                  );
                                  if (picked == null) return;
                                  final bytes = await picked.xFile.readAsBytes();
                                  if (bytes.isNotEmpty && bytes.length < 4 * 1024 * 1024) {
                                    setSheetState(() {
                                      avatarBase64 = base64Encode(bytes);
                                    });
                                  }
                                },
                                icon: const Icon(Icons.photo_rounded, size: 16),
                                label: const Text('Pick Photo'),
                              ),
                              if (avatarBase64.isNotEmpty)
                                TextButton(
                                  onPressed: () =>
                                      setSheetState(() => avatarBase64 = ''),
                                  child: const Text('Remove'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final col in _avatarColors)
                          GestureDetector(
                            onTap: () => setSheetState(
                              () => colorVal = col.toARGB32(),
                            ),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: col,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colorVal == col.toARGB32()
                                      ? c.foreground
                                      : Colors.transparent,
                                  width: 2.2,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Display Name',
                        hintText: 'Your name',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: handleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Handle',
                        hintText: '@yourhandle',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: bioCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Bio',
                        hintText: 'Music taste or tagline',
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () {
                          var handle = handleCtrl.text.trim();
                          if (handle.isNotEmpty && !handle.startsWith('@')) {
                            handle = '@$handle';
                          }
                          Navigator.pop(
                            sheetCtx,
                            current.copyWith(
                              displayName: nameCtrl.text.trim().isEmpty
                                  ? 'Music Lover'
                                  : nameCtrl.text.trim(),
                              handle: handle.isEmpty ? '@songnest' : handle,
                              bio: bioCtrl.text.trim(),
                              avatarColorValue: colorVal,
                              avatarBase64: avatarBase64,
                            ),
                          );
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: c.primary,
                          foregroundColor: c.primaryForeground,
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: const Text('Save Profile'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved != null) {
      await ref.read(userProfileProvider.notifier).updateProfile(saved);
      ref.read(toastProvider.notifier).show('Profile updated');
    }
  }

  Future<void> _exportBackup({required bool shareAfter}) async {
    setState(() => _exporting = true);
    try {
      Haptics.mediumImpact();
      final file = await SongnestBackupService.saveBackupToFile(
        db: ref.read(localDbProvider),
        prefs: ref.read(prefsStoreProvider),
      );
      if (mounted) setState(() => _lastBackupPath = file.path);
      if (shareAfter) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path)],
            text:
                'Songnest Offline Backup (.songnest) — upload in Songnest Account Center after reinstalling to restore your profile, playlists & liked songs.',
          ),
        );
      } else {
        ref.read(toastProvider.notifier).show('Saved backup: ${file.path}');
      }
    } catch (e) {
      ref.read(toastProvider.notifier).show('Backup failed: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _importBackup() async {
    setState(() => _importing = true);
    try {
      await pickAndSeedSongnestBackup(context, ref);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final profile = ref.watch(userProfileProvider);
    final data = ref.watch(musicDataProvider);
    final playlists = ref.watch(playlistsProvider);
    final navCtrl = ref.read(navigationProvider.notifier);
    final avatarBytes = profile.avatarBytes;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, widget.topInset + 10, 16, widget.bottomInset + 20),
      children: [
        Builder(builder: (context) {
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
        // Profile Hero Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: c.border.withValues(alpha: 0.7)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: profile.avatarColor,
                      shape: BoxShape.circle,
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: avatarBytes != null
                        ? Image.memory(
                            avatarBytes,
                            width: 68,
                            height: 68,
                            fit: BoxFit.cover,
                          )
                        : Text(
                            profile.initials,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: Colors.black,
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                            color: c.foreground,
                          ),
                        ),
                        Text(
                          profile.handle,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: c.primary,
                          ),
                        ),
                        if (profile.bio.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            profile.bio,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.mutedForeground,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _editProfile(profile),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.edit_rounded, size: 17),
                      label: const Text('Edit Profile'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => showShareProfileSheet(
                        context,
                        profile: profile,
                        likedCount: data.likedRows.length,
                        playlistCount: playlists.userPlaylists.length,
                        offlineCount: data.library.length,
                        recentCount: playlists.recentlyPlayed.length,
                        topRecent: playlists.recentlyPlayed,
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: c.primaryForeground,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.share_rounded, size: 17),
                      label: const Text('Share PNG'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Personal Stats Grid
        Row(
          children: [
            _AccountStatTile(
              icon: Icons.favorite_rounded,
              label: 'Liked',
              value: '${data.likedRows.length}',
              onTap: () => navCtrl.go(AppPage.liked),
            ),
            const SizedBox(width: 8),
            _AccountStatTile(
              icon: Icons.queue_music_rounded,
              label: 'Playlists',
              value: '${playlists.userPlaylists.length}',
              onTap: () => navCtrl.go(AppPage.library),
            ),
            const SizedBox(width: 8),
            _AccountStatTile(
              icon: Icons.download_done_rounded,
              label: 'Offline',
              value: '${data.library.length}',
              onTap: () => navCtrl.go(AppPage.library),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // Cloud Sync Card
        _CloudSyncCard(ref: ref),

        const SizedBox(height: 14),

        // Portable Offline Backup & Fresh-Reinstall Seed Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: c.primary.withValues(alpha: 0.38)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c.primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.backup_rounded,
                      color: c.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Offline Backup & Reinstall Seed',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: c.foreground,
                          ),
                        ),
                        Text(
                          'Portable .songnest archive (SHA-256 verified)',
                          style: TextStyle(
                            fontSize: 12,
                            color: c.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Save your display name, avatar, custom & imported playlists, liked songs, play history, lyrics offsets, and theme/font settings to a single .songnest file. Even after reinstalling Songnest on a new phone, upload it here to auto-recognize and seed everything back.',
                style: TextStyle(
                  fontSize: 12.8,
                  height: 1.45,
                  color: c.mutedForeground,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _exporting
                          ? null
                          : () => _exportBackup(shareAfter: true),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: c.primaryForeground,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: _exporting
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: c.primaryForeground,
                              ),
                            )
                          : const Icon(Icons.save_alt_rounded, size: 18),
                      label: const Text('Save & Share Backup'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _exporting
                          ? null
                          : () => _exportBackup(shareAfter: false),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.folder_rounded, size: 17),
                      label: const Text('Save Locally'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _importing ? null : _importBackup,
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      icon: const Icon(Icons.upload_file_rounded, size: 17),
                      label: const Text('Upload & Seed'),
                    ),
                  ),
                ],
              ),
              if (_lastBackupPath != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Last saved: $_lastBackupPath',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: c.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Quick links: Guide & Replay Onboarding
        Material(
          color: c.card,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: c.border.withValues(alpha: 0.65)),
          ),
          child: Column(
            children: [
              ListTile(
                onTap: widget.onOpenGuide,
                leading: Icon(Icons.menu_book_rounded, color: c.primary),
                title: Text(
                  'Songnest App Guide',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: c.foreground,
                  ),
                ),
                subtitle: Text(
                  'How to auto-pull playlists, share PNGs & restore backups',
                  style: TextStyle(fontSize: 12, color: c.mutedForeground),
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: c.mutedForeground,
                ),
              ),
              Divider(height: 1, color: c.border.withValues(alpha: 0.5)),
              ListTile(
                onTap: widget.onReplayOnboarding,
                leading: Icon(Icons.auto_awesome_rounded, color: c.primary),
                title: Text(
                  'Replay Welcome Onboarding',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: c.foreground,
                  ),
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: c.mutedForeground,
                ),
              ),
            ],
          ),
        ),
            ],
          );
          if (!isDesktop) return content;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: content,
            ),
          );
        }),
      ],
    );
  }
}

class _AccountStatTile extends StatelessWidget {
  const _AccountStatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border.withValues(alpha: 0.65)),
          ),
          child: Column(
            children: [
              Icon(icon, size: 20, color: c.primary),
              const SizedBox(height: 6),
              Text(
                value,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: c.foreground,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: c.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CloudSyncCard extends StatelessWidget {
  const _CloudSyncCard({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final authState = ref.watch(authProvider);
    final syncStatus = ref.watch(likesSyncProvider);
    final isAuth = authState.value is AuthAuthenticated;
    final authData =
        isAuth ? authState.value as AuthAuthenticated : null;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isAuth
              ? c.primary.withValues(alpha: 0.38)
              : c.border.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.cloud_sync_rounded,
                  color: c.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cloud Sync',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: c.foreground,
                      ),
                    ),
                    Text(
                      isAuth
                          ? authData!.email
                          : 'Sign in to sync liked songs across devices',
                      style: TextStyle(
                        fontSize: 12,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!isAuth) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AuthScreen(
                        onSuccess: () {
                          Navigator.of(context).pop();
                          ref.read(toastProvider.notifier).show('Signed in!');
                        },
                      ),
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: c.primaryForeground,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.login_rounded, size: 18),
                label: const Text('Sign In / Create Account'),
              ),
            ),
          ] else ...[
            if (syncStatus.syncing)
              Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Syncing...',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.primary,
                    ),
                  ),
                ],
              )
            else if (syncStatus.lastSyncAt != null)
              Text(
                'Last synced: ${_formatSyncTime(syncStatus.lastSyncAt!)}',
                style: TextStyle(
                  fontSize: 12,
                  color: c.mutedForeground,
                ),
              ),
            if (syncStatus.lastError != null) ...[
              const SizedBox(height: 4),
              Text(
                syncStatus.lastError!,
                style: TextStyle(
                  fontSize: 11.5,
                  color: c.destructive,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: syncStatus.syncing
                        ? null
                        : () async {
                            await ref
                                .read(likesSyncProvider.notifier)
                                .syncNow();
                            final musicCtrl =
                                ref.read(musicDataProvider.notifier);
                            await musicCtrl.refreshLikes();
                          },
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                    icon: const Icon(Icons.sync_rounded, size: 17),
                    label: const Text('Sync Now'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: c.card,
                          title: Text(
                            'Sign Out?',
                            style: TextStyle(color: c.foreground),
                          ),
                          content: Text(
                            'Your local data will be kept. Cloud sync will stop until you sign in again.',
                            style: TextStyle(color: c.mutedForeground),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              style: FilledButton.styleFrom(
                                backgroundColor: c.destructive,
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Sign Out'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true) {
                        await ref.read(authProvider.notifier).signOut();
                        await ref
                            .read(prefsStoreProvider)
                            .clearSyncLikesCursor();
                        ref.read(toastProvider.notifier).show('Signed out');
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      side: BorderSide(
                          color: c.destructive.withValues(alpha: 0.5)),
                    ),
                    icon: Icon(Icons.logout_rounded,
                        size: 17, color: c.destructive),
                    label: Text(
                      'Sign Out',
                      style: TextStyle(color: c.destructive),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _formatSyncTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}

class _BackupSummaryRow extends StatelessWidget {
  const _BackupSummaryRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Icon(icon, size: 15, color: c.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: c.mutedForeground),
            ),
          ),
        ],
      ),
    );
  }
}
