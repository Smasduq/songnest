import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/songnest_theme.dart';

/// Displays track cover artwork from either a local `file://` path (offline
/// downloads) or a remote `http(s)://` URL with graceful fallback.
class SongArtwork extends StatelessWidget {
  const SongArtwork({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.borderRadius = 12,
    this.fit = BoxFit.cover,
    this.iconSize,
  });

  final String url;
  final double? width;
  final double? height;
  final double borderRadius;
  final BoxFit fit;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final placeholder = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            c.foreground.withValues(alpha: 0.22),
            c.foreground.withValues(alpha: 0.06),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        LucideIcons.music,
        size: iconSize ?? ((width ?? 48) * 0.4),
        color: c.mutedForeground.withValues(alpha: 0.7),
      ),
    );

    final trimmed = url.trim();
    if (trimmed.isEmpty) return placeholder;

    if (trimmed.startsWith('file://')) {
      final file = File(trimmed.substring(7));
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Image.file(
          file,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, _, _) => placeholder,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: CachedNetworkImage(
        imageUrl: trimmed,
        width: width,
        height: height,
        fit: fit,
        placeholder: (_, _) => placeholder,
        errorWidget: (_, _, _) => placeholder,
      ),
    );
  }
}

/// Raw image widget supporting both `file://` local cover files and remote
/// `http(s)://` URLs — suitable for blurred ambient backdrops.
class SongArtworkImage extends StatelessWidget {
  const SongArtworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.color,
    this.colorBlendMode,
  });

  final String url;
  final BoxFit fit;
  final Color? color;
  final BlendMode? colorBlendMode;

  @override
  Widget build(BuildContext context) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    if (trimmed.startsWith('file://')) {
      return Image.file(
        File(trimmed.substring(7)),
        fit: fit,
        color: color,
        colorBlendMode: colorBlendMode,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return CachedNetworkImage(
      imageUrl: trimmed,
      fit: fit,
      color: color,
      colorBlendMode: colorBlendMode,
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }
}
