import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Vivid two-color pair derived from track cover art.
/// Mirrors `web/src/lib/artwork-colors.ts` (48x48 downscale, 12 hue bins,
/// circular vector averaging, lifted saturation/lightness, `#9E7AFF`/`#FE8BBB`
/// fallback).
class ArtworkPalette {
  const ArtworkPalette({required this.first, required this.second});

  final Color first;
  final Color second;

  static const ArtworkPalette fallback = ArtworkPalette(
    first: Color(0xFF9E7AFF),
    second: Color(0xFFFE8BBB),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ArtworkPalette &&
          first.toARGB32() == other.first.toARGB32() &&
          second.toARGB32() == other.second.toARGB32();

  @override
  int get hashCode => Object.hash(first.toARGB32(), second.toARGB32());
}

class ArtworkColorExtractor {
  ArtworkColorExtractor({http.Client? Function()? clientFactory})
      : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client? Function() _clientFactory;
  final Map<String, ArtworkPalette> _cache = {};

  static const int _sampleSize = 48;
  static const int _bins = 12;

  ArtworkPalette? cached(String url) => _cache[url];

  Future<ArtworkPalette> extractFromUrl(String url) async {
    if (url.trim().isEmpty) return ArtworkPalette.fallback;
    final existing = _cache[url];
    if (existing != null) return existing;

    if (url.startsWith('file://')) {
      try {
        final bytes = await File(url.substring(7)).readAsBytes();
        final palette = await extractFromBytes(bytes);
        _cache[url] = palette;
        return palette;
      } catch (_) {
        return ArtworkPalette.fallback;
      }
    }

    final client = _clientFactory() ?? http.Client();
    try {
      final res = await client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300 || res.bodyBytes.isEmpty) {
        return ArtworkPalette.fallback;
      }
      final palette = await extractFromBytes(res.bodyBytes);
      _cache[url] = palette;
      return palette;
    } catch (_) {
      return ArtworkPalette.fallback;
    } finally {
      client.close();
    }
  }

  Future<ArtworkPalette> extractFromBytes(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: _sampleSize,
        targetHeight: _sampleSize,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) return ArtworkPalette.fallback;
        return extractFromRgba(data.buffer.asUint8List());
      } finally {
        image.dispose();
        codec.dispose();
      }
    } catch (_) {
      return ArtworkPalette.fallback;
    }
  }

  /// Pure pixel bucketing algorithm (directly unit-testable without image decoding).
  static ArtworkPalette extractFromRgba(Uint8List rgba) {
    final counts = List<int>.filled(_bins, 0);
    final sinSum = List<double>.filled(_bins, 0);
    final cosSum = List<double>.filled(_bins, 0);
    final satSum = List<double>.filled(_bins, 0);

    for (int i = 0; i + 3 < rgba.length; i += 4) {
      final a = rgba[i + 3];
      if (a < 128) continue;
      final r = rgba[i] / 255.0;
      final g = rgba[i + 1] / 255.0;
      final b = rgba[i + 2] / 255.0;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final l = (maxC + minC) / 2.0;
      final d = maxC - minC;
      final s = d == 0
          ? 0.0
          : d / (1.0 - (2.0 * l - 1.0).abs());
      if (s < 0.3 || l < 0.2 || l > 0.85) continue;

      double h;
      if (d == 0) {
        h = 0;
      } else if (maxC == r) {
        h = 60.0 * (((g - b) / d) % 6.0);
      } else if (maxC == g) {
        h = 60.0 * ((b - r) / d + 2.0);
      } else {
        h = 60.0 * ((r - g) / d + 4.0);
      }
      if (h < 0) h += 360.0;

      final bin = ((h / 360.0) * _bins).floor() % _bins;
      final rad = h * math.pi / 180.0;
      counts[bin]++;
      sinSum[bin] += math.sin(rad);
      cosSum[bin] += math.cos(rad);
      satSum[bin] += s;
    }

    int bestBin = -1;
    for (int b = 0; b < _bins; b++) {
      if (counts[b] > 0 && (bestBin < 0 || counts[b] > counts[bestBin])) {
        bestBin = b;
      }
    }
    if (bestBin < 0) return ArtworkPalette.fallback;

    double binHue(int b) {
      final deg = math.atan2(sinSum[b], cosSum[b]) * 180.0 / math.pi;
      return (deg + 360.0) % 360.0;
    }

    int runnerUp = -1;
    for (int b = 0; b < _bins; b++) {
      if (counts[b] == 0) continue;
      final dist = math.min((b - bestBin).abs(), _bins - (b - bestBin).abs());
      if (dist < 2) continue;
      if (runnerUp < 0 || counts[b] > counts[runnerUp]) {
        runnerUp = b;
      }
    }

    final h1 = binHue(bestBin);
    final s1 = math.max(0.7, satSum[bestBin] / counts[bestBin]).clamp(0.0, 1.0);
    final first = HSLColor.fromAHSL(1.0, h1, s1, 0.65).toColor();

    final double h2;
    final double s2;
    if (runnerUp >= 0) {
      h2 = binHue(runnerUp);
      s2 = math.max(0.7, satSum[runnerUp] / counts[runnerUp]).clamp(0.0, 1.0);
    } else {
      h2 = (h1 + 40.0) % 360.0;
      s2 = s1;
    }
    final second = HSLColor.fromAHSL(1.0, h2, s2, 0.65).toColor();

    return ArtworkPalette(first: first, second: second);
  }
}
