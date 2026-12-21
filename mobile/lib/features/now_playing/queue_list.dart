import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../player/player_controller.dart';

/// Up-next queue split into explicitly queued rows (grip-handle reorder +
/// swipe-left remove) and planned library tracks, mirroring `queue-list.tsx`.
class QueueList extends ConsumerWidget {
  const QueueList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final ctrl = ref.read(playerProvider.notifier);
    final activeId = player.activeQueueId;

    final visibleQueued = <Song>[];
    for (final id in player.pendingQueueIds) {
      if (id == activeId || player.transientIds.contains(id)) continue;
      for (final t in player.queue) {
        if (t.id == id) {
          visibleQueued.add(t);
          break;
        }
      }
    }

    final upcomingLibrary = <Song>[];
    for (final id in player.upNextIds) {
      if (id == activeId) continue;
      for (final t in player.library) {
        if (t.id == id) {
          upcomingLibrary.add(t);
          break;
        }
      }
    }

    if (visibleQueued.isEmpty && upcomingLibrary.isEmpty) {
      return const EmptyState(
        icon: LucideIcons.listMusic,
        variant: EmptyStateVariant.inline,
        title: 'Nothing up next',
        body: 'Swipe a song right or use ⋯ → Add to queue.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (visibleQueued.isNotEmpty)
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: visibleQueued.length,
            onReorderItem: (oldIndex, newIndex) {
              final next = [...visibleQueued];
              final item = next.removeAt(oldIndex);
              next.insert(newIndex, item);
              ctrl.setQueueOrder(next);
            },
            itemBuilder: (context, index) {
              final song = visibleQueued[index];
              return Padding(
                key: ValueKey('q-${song.id}'),
                padding: const EdgeInsets.only(bottom: 6),
                child: Dismissible(
                  key: ValueKey('dismiss-${song.id}'),
                  direction: DismissDirection.endToStart,
                  onDismissed: (_) => ctrl.removeFromQueue(song.id),
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 18),
                    decoration: BoxDecoration(
                      color: context.colors.destructive,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      LucideIcons.trash2,
                      size: 18,
                      color: context.colors.destructiveForeground,
                    ),
                  ),
                  child: _QueueRow(
                    song: song,
                    subtitle: 'Queued · ${song.artist}',
                    dragIndex: index,
                    onTap: () => ctrl.playQueuedOrUpcoming(song.id),
                  ),
                ),
              );
            },
          ),
        for (final song in upcomingLibrary)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _QueueRow(
              song: song,
              subtitle: 'Next from library · ${song.artist}',
              showPlayIcon: true,
              onTap: () => ctrl.playQueuedOrUpcoming(song.id),
            ),
          ),
      ],
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.song,
    required this.subtitle,
    required this.onTap,
    this.dragIndex,
    this.showPlayIcon = false,
  });

  final Song song;
  final String subtitle;
  final VoidCallback onTap;
  final int? dragIndex;
  final bool showPlayIcon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.background.withValues(alpha: 0.55),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.border.withValues(alpha: 0.3)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              if (dragIndex != null)
                ReorderableDragStartListener(
                  index: dragIndex!,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(
                      LucideIcons.gripVertical,
                      size: 16,
                      color: c.mutedForeground,
                    ),
                  ),
                )
              else
                const SizedBox(width: 28),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: song.coverUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: song.coverUrl,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: 44,
                        height: 44,
                        color: c.muted,
                        alignment: Alignment.center,
                        child: Icon(
                          LucideIcons.music,
                          size: 16,
                          color: c.mutedForeground,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.foreground,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              if (showPlayIcon)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    LucideIcons.play,
                    size: 16,
                    color: c.foreground,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
