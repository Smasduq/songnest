import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songnest_mobile/core/artwork/artwork_color_extractor.dart';

void main() {
  test('monochrome grayscale image falls back to default Songnest palette', () {
    final rgba = Uint8List.fromList([
      128, 128, 128, 255,
      20, 20, 20, 255,
      245, 245, 245, 255,
    ]);
    expect(ArtworkColorExtractor.extractFromRgba(rgba), ArtworkPalette.fallback);
  });

  test('extracts two distinct vivid hues when artwork has separated colors', () {
    final bytes = <int>[];
    // 10 red pixels (hue ~0)
    for (var i = 0; i < 10; i++) {
      bytes.addAll([230, 40, 40, 255]);
    }
    // 6 blue pixels (hue ~240, >= 2 bins away)
    for (var i = 0; i < 6; i++) {
      bytes.addAll([40, 60, 230, 255]);
    }
    final palette = ArtworkColorExtractor.extractFromRgba(
      Uint8List.fromList(bytes),
    );
    expect(palette, isNot(ArtworkPalette.fallback));
    final hsl1 = HSLColor.fromColor(palette.first);
    final hsl2 = HSLColor.fromColor(palette.second);
    expect(hsl1.saturation, greaterThanOrEqualTo(0.69));
    expect(hsl2.saturation, greaterThanOrEqualTo(0.69));
    expect((hsl1.hue - hsl2.hue).abs(), greaterThan(60));
  });

  test('single hue artwork rotates secondary color by +40 degrees', () {
    final bytes = <int>[];
    for (var i = 0; i < 12; i++) {
      bytes.addAll([40, 210, 60, 255]); // green (~127 deg)
    }
    final palette = ArtworkColorExtractor.extractFromRgba(
      Uint8List.fromList(bytes),
    );
    final hsl1 = HSLColor.fromColor(palette.first);
    final hsl2 = HSLColor.fromColor(palette.second);
    final diff = (hsl2.hue - hsl1.hue + 360) % 360;
    expect(diff, closeTo(40, 2));
  });
}
