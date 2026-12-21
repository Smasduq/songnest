import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation_controller.dart';
import '../../core/theme/songnest_theme.dart';
import '../library/music_data_controller.dart';

/// Top-of-main Downloader health banners mirroring `web/src/App.tsx`:
/// `outdated` (inline Update), `rate_limited` (Fix -> Diagnostics),
/// `js_runtime_missing` (Details -> Diagnostics).
class DownloaderHealthBanner extends ConsumerWidget {
  const DownloaderHealthBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
      musicDataProvider.select((s) => s.downloaderStatus),
    );
    if (status == null) return const SizedBox.shrink();

    final c = context.colors;
    String? message;
    String? actionLabel;
    VoidCallback? onAction;

    switch (status.health) {
      case 'outdated':
        message = 'Downloader needs an update.';
        actionLabel = 'Update';
        onAction = () =>
            ref.read(musicDataProvider.notifier).updateDownloaderInline();
        break;
      case 'rate_limited':
        message =
            'The source is rate limiting requests — streaming and downloads may fail. Signing in with YouTube usually fixes it.';
        actionLabel = 'Fix';
        onAction = () =>
            ref.read(navigationProvider.notifier).go(AppPage.diagnostics);
        break;
      case 'js_runtime_missing':
        message =
            'A JavaScript runtime is needed — install Deno or Node 22+, then re-check.';
        actionLabel = 'Details';
        onAction = () =>
            ref.read(navigationProvider.notifier).go(AppPage.diagnostics);
        break;
      default:
        return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: c.card.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.border.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: c.mutedForeground,
                ),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: c.primary,
                foregroundColor: c.primaryForeground,
                shape: const StadiumBorder(),
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              ),
              child: Text(
                actionLabel,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
