import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/songnest_theme.dart';
import 'playful_motion.dart';

enum EmptyStateVariant { hero, inline }

/// Matches `web/src/components/empty-state.tsx`.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.variant = EmptyStateVariant.hero,
    this.action,
    this.buddyMood,
  });

  final IconData icon;
  final String title;
  final String body;
  final EmptyStateVariant variant;
  final Widget? action;
  final VinylBuddyMood? buddyMood;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hero = variant == EmptyStateVariant.hero;
    final badgeSize = hero ? 64.0 : 44.0;
    final iconSize = hero ? 28.0 : 20.0;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: 24,
          vertical: hero ? 32 : 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (context.playfulMotion)
              VinylBuddy(
                mood: buddyMood ?? VinylBuddyMood.happy,
                size: hero ? 86 : 64,
              )
            else
              Container(
                width: badgeSize,
                height: badgeSize,
                decoration: BoxDecoration(
                  color: const Color(0xFF010002),
                  borderRadius: BorderRadius.circular(hero ? 20 : 14),
                  border: Border.all(
                    color: const Color(0xFF838486).withValues(alpha: 0.4),
                  ),
                ),
                alignment: Alignment.center,
                child:
                    Icon(icon, size: iconSize, color: const Color(0xFFFEFEFE)),
              ),
            SizedBox(height: hero ? 18 : 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: hero ? 21 : 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: c.foreground,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: hero ? 14 : 13,
                  height: 1.45,
                  color: c.mutedForeground,
                ),
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Offline / unreachable state with friendly copy and optional secondary action
/// (e.g. jump to offline Library or switch back to On-Device mode).
class OfflineState extends StatelessWidget {
  const OfflineState({
    super.key,
    this.title,
    this.body,
    this.detail,
    required this.onRetry,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String? title;
  final String? body;
  final String? detail;
  final VoidCallback onRetry;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return EmptyState(
      icon: LucideIcons.wifiOff,
      buddyMood: VinylBuddyMood.offline,
      title: title ?? "You're offline",
      body: body ?? 'Check your internet connection and try again.',
      action: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (detail != null && detail!.trim().isNotEmpty) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                detail!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: c.mutedForeground.withValues(alpha: 0.85),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: c.primaryForeground,
                  shape: const StadiumBorder(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                ),
                icon: const Icon(LucideIcons.refreshCw, size: 16),
                label: const Text(
                  'Retry',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (secondaryLabel != null && onSecondary != null)
                OutlinedButton(
                  onPressed: onSecondary,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.foreground,
                    side: BorderSide(color: c.border.withValues(alpha: 0.65)),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                  ),
                  child: Text(
                    secondaryLabel!,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
