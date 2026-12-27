import 'package:flutter/material.dart';

import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/liquid_glass.dart';
import '../../shared/widgets/playful_motion.dart';

/// Visual tile shape assigned dynamically from a collection's song count.
enum BentoTileSpan {
  /// Full-width 2×1 horizontal rectangle for large collections (≥25 songs).
  heroWide,

  /// Tall 1×2 vertical feature card for medium collections (10–24 songs).
  tall,

  /// Compact 1×1 square card for smaller collections (<10 songs).
  square,
}

/// Data model for a single collection tile inside [LibraryBentoGrid].
class LibraryBentoItem {
  const LibraryBentoItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.songCount,
    required this.artwork,
    required this.onTap,
    this.badge,
    this.accentColor,
    this.onQuickPlay,
    this.isCircular = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final int songCount;
  final Widget artwork;
  final VoidCallback onTap;
  final String? badge;
  final Color? accentColor;
  final VoidCallback? onQuickPlay;
  final bool isCircular;
}

/// A packed row inside the 2-column Bento layout (guaranteed zero holes).
sealed class BentoRow {
  const BentoRow();
}

class BentoHeroWideRow extends BentoRow {
  const BentoHeroWideRow(this.item, {this.compact = false});
  final LibraryBentoItem item;
  final bool compact;
}

class BentoAsymmetricRow extends BentoRow {
  const BentoAsymmetricRow({
    required this.tallItem,
    required this.topCompact,
    required this.bottomCompact,
    required this.tallOnLeft,
  });

  final LibraryBentoItem tallItem;
  final LibraryBentoItem topCompact;
  final LibraryBentoItem bottomCompact;
  final bool tallOnLeft;
}

class BentoPairRow extends BentoRow {
  const BentoPairRow(
    this.left,
    this.right, {
    this.tall = false,
    this.leftFlex = 10,
    this.rightFlex = 10,
  });

  final LibraryBentoItem left;
  final LibraryBentoItem right;
  final bool tall;
  final int leftFlex;
  final int rightFlex;
}

/// Computes the preferred [BentoTileSpan] for a collection based on its track count.
BentoTileSpan bentoSpanForSongCount(int songCount) {
  if (songCount >= 25) return BentoTileSpan.heroWide;
  if (songCount >= 10) return BentoTileSpan.tall;
  return BentoTileSpan.square;
}

/// Packs [items] into hole-free, multi-column [BentoRow]s driven by relative
/// song counts so rectangles and squares always sit beside each other (never
/// degenerating into a vertical stack of full-width list bars).
List<BentoRow> buildBentoRows(List<LibraryBentoItem> items) {
  if (items.isEmpty) return const [];
  if (items.length == 1) {
    return [BentoHeroWideRow(items.first)];
  }

  BentoPairRow makeProportionalPair(
    LibraryBentoItem a,
    LibraryBentoItem b, {
    bool tall = false,
  }) {
    final maxC = a.songCount >= b.songCount ? a.songCount : b.songCount;
    final minC = a.songCount <= b.songCount ? a.songCount : b.songCount;
    if (maxC >= 5 && maxC >= minC * 2) {
      return a.songCount >= b.songCount
          ? BentoPairRow(a, b, tall: tall, leftFlex: 13, rightFlex: 9)
          : BentoPairRow(a, b, tall: tall, leftFlex: 9, rightFlex: 13);
    }
    return BentoPairRow(a, b, tall: tall);
  }

  if (items.length == 2) {
    return [makeProportionalPair(items[0], items[1], tall: true)];
  }

  final rows = <BentoRow>[];
  final remaining = List<LibraryBentoItem>.from(items);
  var tallOnLeft = true;
  var allowHeroNext = remaining.length >= 4;

  while (remaining.isNotEmpty) {
    if (remaining.length == 1) {
      rows.add(BentoHeroWideRow(remaining.removeAt(0), compact: true));
      break;
    }
    if (remaining.length == 2) {
      rows.add(
        makeProportionalPair(remaining.removeAt(0), remaining.removeAt(0)),
      );
      break;
    }
    if (remaining.length == 3) {
      // Pick the largest of the 3 as the tall vertical feature card, with the
      // other 2 stacked neatly beside it to form an asymmetric Bento cluster.
      var bestIdx = 0;
      for (var i = 1; i < remaining.length; i++) {
        if (remaining[i].songCount > remaining[bestIdx].songCount) {
          bestIdx = i;
        }
      }
      final tallItem = remaining.removeAt(bestIdx);
      final topCompact = remaining.removeAt(0);
      final bottomCompact = remaining.removeAt(0);
      rows.add(
        BentoAsymmetricRow(
          tallItem: tallItem,
          topCompact: topCompact,
          bottomCompact: bottomCompact,
          tallOnLeft: tallOnLeft,
        ),
      );
      tallOnLeft = !tallOnLeft;
      break;
    }

    // 4+ items remaining: alternate between a 3-item asymmetric cluster
    // (tall rectangle beside 2 stacked cards) and a hero-wide + proportional
    // side-by-side pair, so we NEVER stack two full-width banners in a row.
    final window = remaining.take(3).toList();
    var bestInWindow = 0;
    for (var i = 1; i < window.length; i++) {
      if (window[i].songCount > window[bestInWindow].songCount) {
        bestInWindow = i;
      }
    }
    final leader = window[bestInWindow];

    if (allowHeroNext &&
        bentoSpanForSongCount(leader.songCount) == BentoTileSpan.heroWide &&
        remaining.length >= 5) {
      final hero = remaining.removeAt(bestInWindow);
      rows.add(BentoHeroWideRow(hero));
      // Immediately follow with a 2-column side-by-side pair.
      rows.add(
        makeProportionalPair(remaining.removeAt(0), remaining.removeAt(0)),
      );
      allowHeroNext = false;
    } else {
      final tallItem = remaining.removeAt(bestInWindow);
      final topCompact = remaining.removeAt(0);
      final bottomCompact = remaining.removeAt(0);
      rows.add(
        BentoAsymmetricRow(
          tallItem: tallItem,
          topCompact: topCompact,
          bottomCompact: bottomCompact,
          tallOnLeft: tallOnLeft,
        ),
      );
      tallOnLeft = !tallOnLeft;
      allowHeroNext = true;
    }
  }

  return rows;
}

/// Song-count-driven modular Bento Grid for Library collections.
class LibraryBentoGrid extends StatelessWidget {
  const LibraryBentoGrid({
    super.key,
    required this.items,
  });

  final List<LibraryBentoItem> items;

  static const double _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final rows = buildBentoRows(items);
    if (rows.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: _gap),
          _buildRow(context, rows[i]),
        ],
      ],
    );
  }

  Widget _buildRow(BuildContext context, BentoRow row) {
    return switch (row) {
      BentoHeroWideRow(:final item, :final compact) => _BentoHeroWideCard(
          item: item,
          compact: compact,
        ),
      BentoAsymmetricRow(
        :final tallItem,
        :final topCompact,
        :final bottomCompact,
        :final tallOnLeft,
      ) =>
        SizedBox(
          height: 258,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: tallOnLeft
                ? [
                    Expanded(
                      flex: 11,
                      child: _BentoVerticalCard(item: tallItem, tall: true),
                    ),
                    const SizedBox(width: _gap),
                    Expanded(
                      flex: 12,
                      child: Column(
                        children: [
                          Expanded(child: _BentoCompactCard(item: topCompact)),
                          const SizedBox(height: _gap),
                          Expanded(
                            child: _BentoCompactCard(item: bottomCompact),
                          ),
                        ],
                      ),
                    ),
                  ]
                : [
                    Expanded(
                      flex: 12,
                      child: Column(
                        children: [
                          Expanded(child: _BentoCompactCard(item: topCompact)),
                          const SizedBox(height: _gap),
                          Expanded(
                            child: _BentoCompactCard(item: bottomCompact),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: _gap),
                    Expanded(
                      flex: 11,
                      child: _BentoVerticalCard(item: tallItem, tall: true),
                    ),
                  ],
          ),
        ),
      BentoPairRow(
        :final left,
        :final right,
        :final tall,
        :final leftFlex,
        :final rightFlex,
      ) =>
        SizedBox(
          height: tall ? 214 : 186,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: leftFlex,
                child: _BentoVerticalCard(item: left, tall: tall),
              ),
              const SizedBox(width: _gap),
              Expanded(
                flex: rightFlex,
                child: _BentoVerticalCard(item: right, tall: tall),
              ),
            ],
          ),
        ),
    };
  }
}

class _BentoCardShell extends StatelessWidget {
  const _BentoCardShell({
    required this.onTap,
    required this.child,
    this.accentColor,
    this.padding = const EdgeInsets.all(12),
  });

  final VoidCallback onTap;
  final Widget child;
  final Color? accentColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(20);

    if (context.isLiquidGlass) {
      return BouncyTap(
        haptic: true,
        onTap: onTap,
        child: LiquidGlassSurface(
          borderRadius: radius,
          tintColor: accentColor ?? (isDark ? const Color(0xFF161820) : Colors.white),
          tintOpacity: accentColor != null ? (isDark ? 0.22 : 0.16) : null,
          useBackdropShader: false,
          showShadow: false,
          padding: padding,
          child: child,
        ),
      );
    }

    return BouncyTap(
      haptic: true,
      onTap: onTap,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: accentColor != null
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accentColor!.withValues(alpha: isDark ? 0.24 : 0.15),
                    c.card,
                  ],
                )
              : null,
          color: accentColor == null ? c.card : null,
          border: Border.all(
            color: (accentColor ?? c.border).withValues(alpha: 0.35),
          ),
        ),
        child: child,
      ),
    );
  }
}

class _BentoHeroWideCard extends StatelessWidget {
  const _BentoHeroWideCard({
    required this.item,
    required this.compact,
  });

  final LibraryBentoItem item;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final artSize = compact ? 74.0 : 98.0;

    return SizedBox(
      height: compact ? 102 : 128,
      child: _BentoCardShell(
        onTap: item.onTap,
        accentColor: item.accentColor,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SizedBox(
              width: artSize,
              height: artSize,
              child: item.isCircular
                  ? ClipOval(child: item.artwork)
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: item.artwork,
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (item.badge != null) ...[
                    _CountPill(
                      label: item.badge!,
                      accent: item.accentColor ?? c.primary,
                    ),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 15.5 : 17.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: c.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
            if (item.onQuickPlay != null && item.songCount > 0) ...[
              const SizedBox(width: 8),
              BouncyTap(
                haptic: true,
                onTap: item.onQuickPlay!,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: 24,
                    color: c.primaryForeground,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BentoVerticalCard extends StatelessWidget {
  const _BentoVerticalCard({
    required this.item,
    required this.tall,
  });

  final LibraryBentoItem item;
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return _BentoCardShell(
      onTap: item.onTap,
      accentColor: item.accentColor,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: item.isCircular
                ? Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: c.primary.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                        child: ClipOval(child: item.artwork),
                      ),
                    ),
                  )
                : Stack(
                    children: [
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: item.artwork,
                        ),
                      ),
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: _CountPill(
                          label: '${item.songCount}',
                          accent: item.accentColor ?? c.primary,
                          solidDark: true,
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 8),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: item.isCircular ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: tall ? 14.5 : 13.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              color: c.foreground,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            item.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: item.isCircular ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: 11.5,
              color: c.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }
}

class _BentoCompactCard extends StatelessWidget {
  const _BentoCompactCard({required this.item});

  final LibraryBentoItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return _BentoCardShell(
      onTap: item.onTap,
      accentColor: item.accentColor,
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            height: 58,
            child: item.isCircular
                ? ClipOval(child: item.artwork)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: item.artwork,
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.foreground,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: c.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({
    required this.label,
    required this.accent,
    this.solidDark = false,
  });

  final String label;
  final Color accent;
  final bool solidDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: solidDark
            ? Colors.black.withValues(alpha: 0.68)
            : accent.withValues(alpha: 0.20),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: solidDark
              ? Colors.white.withValues(alpha: 0.22)
              : accent.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: solidDark ? Colors.white : accent,
        ),
      ),
    );
  }
}
