import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';

/// Songnest community invite (mirrors `web/src/components/settings-panel.tsx`).
const String kWhatsappCommunityUrl =
    'https://chat.whatsapp.com/COutxvPnS4J3W5vyDSeWxv';

/// Full-screen slide-in Settings sheet matching `settings-sheet.tsx` +
/// `settings-panel.tsx`, plus collapsible Server/Accounts URL overrides
/// for LAN testing & self-hosting.
class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({
    super.key,
    required this.onClose,
    required this.onOpenProfile,
    required this.onOpenDiagnostics,
    required this.onOpenUpdates,
  });

  final VoidCallback onClose;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenDiagnostics;
  final VoidCallback onOpenUpdates;

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  bool _showConnection = false;
  late final TextEditingController _musicUrlCtrl;
  late final TextEditingController _accountsUrlCtrl;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(prefsStoreProvider);
    _musicUrlCtrl = TextEditingController(text: prefs.getMusicServerUrl());
    _accountsUrlCtrl = TextEditingController(text: prefs.getAccountsUrl());
  }

  @override
  void dispose() {
    _musicUrlCtrl.dispose();
    _accountsUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _openWhatsApp() async {
    final uri = Uri.parse(kWhatsappCommunityUrl);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ref.read(toastProvider.notifier).show("Couldn't open community link");
      }
    } catch (_) {
      if (mounted) {
        ref.read(toastProvider.notifier).show("Couldn't open community link");
      }
    }
  }

  Future<void> _saveUrls() async {
    final prefs = ref.read(prefsStoreProvider);
    await prefs.setMusicServerUrl(_musicUrlCtrl.text);
    await prefs.setAccountsUrl(_accountsUrlCtrl.text);
    if (!mounted) return;
    ref.read(toastProvider.notifier).show('Server settings saved');
    await ref.read(serverHealthProvider.notifier).boot();
  }

  Future<void> _resetUrls() async {
    final prefs = ref.read(prefsStoreProvider);
    await prefs.resetMusicServerUrl();
    await prefs.resetAccountsUrl();
    if (!mounted) return;
    _musicUrlCtrl.text = kDefaultMusicServerUrl;
    _accountsUrlCtrl.text = kDefaultAccountsUrl;
    ref.read(toastProvider.notifier).show('Reset to default servers');
    await ref.read(serverHealthProvider.notifier).boot();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final themeMode = ref.watch(themeModeProvider);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Material(
      color: c.background,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.only(
              top: topPad + 8,
              left: 16,
              right: 16,
              bottom: 8,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: widget.onClose,
                  tooltip: 'Close settings',
                  icon: Icon(
                    LucideIcons.chevronLeft,
                    color: c.mutedForeground,
                  ),
                ),
                Text(
                  'SETTINGS',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 3.0,
                    color: c.mutedForeground,
                  ),
                ),
                const SizedBox(width: 48),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad + 24),
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.palette,
                      size: 14,
                      color: c.mutedForeground,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'THEMES',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2.2,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: c.subtleFill,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      _ThemeOption(
                        label: 'Light',
                        icon: LucideIcons.sun,
                        selected: themeMode == ThemeMode.light,
                        onTap: () => ref
                            .read(themeModeProvider.notifier)
                            .setThemeMode(ThemeMode.light),
                      ),
                      _ThemeOption(
                        label: 'Dark',
                        icon: LucideIcons.moon,
                        selected: themeMode == ThemeMode.dark,
                        onTap: () => ref
                            .read(themeModeProvider.notifier)
                            .setThemeMode(ThemeMode.dark),
                      ),
                      _ThemeOption(
                        label: 'System',
                        icon: LucideIcons.monitor,
                        selected: themeMode == ThemeMode.system,
                        onTap: () => ref
                            .read(themeModeProvider.notifier)
                            .setThemeMode(ThemeMode.system),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _SettingsTile(
                  icon: LucideIcons.circleUserRound,
                  label: 'Profile',
                  emphasize: true,
                  onTap: () {
                    widget.onOpenProfile();
                    widget.onClose();
                  },
                ),
                const SizedBox(height: 10),
                _SettingsTile(
                  icon: LucideIcons.wrench,
                  label: 'Downloader diagnostics',
                  onTap: () {
                    widget.onOpenDiagnostics();
                    widget.onClose();
                  },
                ),
                const SizedBox(height: 10),
                _SettingsTile(
                  icon: LucideIcons.arrowDownToLine,
                  label: 'App updates',
                  onTap: () {
                    widget.onOpenUpdates();
                    widget.onClose();
                  },
                ),
                const SizedBox(height: 10),
                _SettingsTile(
                  icon: LucideIcons.messagesSquare,
                  label: 'Join our WhatsApp community',
                  onTap: _openWhatsApp,
                ),
                const SizedBox(height: 20),
                _SettingsTile(
                  icon: LucideIcons.server,
                  label: 'Server connection (Advanced)',
                  trailing: Icon(
                    _showConnection
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 16,
                    color: c.mutedForeground,
                  ),
                  onTap: () =>
                      setState(() => _showConnection = !_showConnection),
                ),
                if (_showConnection) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: c.border.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Music server URL',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: c.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _musicUrlCtrl,
                          keyboardType: TextInputType.url,
                          style: TextStyle(fontSize: 14, color: c.foreground),
                          decoration: const InputDecoration(
                            hintText: 'http://127.0.0.1:8787',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Accounts server URL',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: c.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _accountsUrlCtrl,
                          keyboardType: TextInputType.url,
                          style: TextStyle(fontSize: 14, color: c.foreground),
                          decoration: const InputDecoration(
                            hintText: 'https://api.songnest.smasduq.xyz',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: _resetUrls,
                                style: OutlinedButton.styleFrom(
                                  shape: const StadiumBorder(),
                                  side: BorderSide(
                                    color: c.border.withValues(alpha: 0.7),
                                  ),
                                ),
                                child: Text(
                                  'Reset',
                                  style: TextStyle(color: c.foreground),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: _saveUrls,
                                style: FilledButton.styleFrom(
                                  backgroundColor: c.primary,
                                  foregroundColor: c.primaryForeground,
                                  shape: const StadiumBorder(),
                                ),
                                child: const Text('Save'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? c.background : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? c.foreground : c.mutedForeground,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: selected ? c.foreground : c.mutedForeground,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 4),
                Icon(LucideIcons.check, size: 12, color: c.foreground),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.emphasize = false,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool emphasize;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.subtleFill,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 18, color: c.mutedForeground),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: emphasize ? FontWeight.w500 : FontWeight.w400,
                    color: emphasize ? c.foreground : c.mutedForeground,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
