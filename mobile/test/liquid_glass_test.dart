import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/main.dart';
import 'package:songnest_mobile/shared/widgets/liquid_glass.dart';
import 'package:songnest_mobile/shared/widgets/liquid_glass_bottom_nav.dart';

void main() {
  test('LiquidGlassConfig round-trips through JSON and PrefsStore with clamping',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PrefsStore(await SharedPreferences.getInstance());

    // Default is Liquid Glass with sliding nav enabled.
    expect(prefs.getLiquidGlassConfig(), equals(LiquidGlassConfig.defaults));
    expect(prefs.getLiquidGlassConfig().isLiquidGlass, isTrue);

    const custom = LiquidGlassConfig(
      style: SongnestSurfaceStyle.classic,
      clarity: LiquidGlassClarity.tinted,
      refraction: 0.35,
      gpuRefraction: false,
      slidingNavBar: false,
    );
    await prefs.setLiquidGlassConfig(custom);
    expect(prefs.getLiquidGlassConfig(), equals(custom));

    // Out-of-range refraction clamps safely to 0.0..1.0.
    final clamped = LiquidGlassConfig.fromJson({
      'style': 'liquid_glass',
      'clarity': 'clear',
      'refraction': 4.2,
      'gpuRefraction': true,
      'slidingNavBar': true,
    });
    expect(clamped.refraction, equals(1.0));
  });

  testWidgets('LiquidGlassSurface renders cleanly across dark/light & Lite mode',
      (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: brightness == Brightness.dark
              ? SongnestTheme.dark(
                  liquidGlass: const LiquidGlassConfig(
                    clarity: LiquidGlassClarity.clear,
                    gpuRefraction: false,
                  ),
                )
              : SongnestTheme.light(
                  liquidGlass: const LiquidGlassConfig(
                    clarity: LiquidGlassClarity.tinted,
                    gpuRefraction: false,
                  ),
                ),
          home: Scaffold(
            body: Center(
              child: LiquidGlassSurface(
                borderRadius: BorderRadius.circular(24),
                padding: const EdgeInsets.all(16),
                child: const Text('Optical Glass'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Optical Glass'), findsOneWidget);
    }
  });

  testWidgets(
      'LiquidGlassBottomNav supports tap and horizontal slide-to-switch tabs',
      (tester) async {
    var selectedIndex = 0;
    const tabs = [
      LiquidNavTab(id: 0, label: 'Home', icon: Icons.home_filled),
      LiquidNavTab(id: 1, label: 'Liked', icon: Icons.favorite),
      LiquidNavTab(id: 2, label: 'Search', icon: Icons.search_rounded),
      LiquidNavTab(id: 3, label: 'Library', icon: Icons.library_music),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: SongnestTheme.dark(),
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: LiquidGlassBottomNav(
                items: tabs,
                currentIndex: selectedIndex,
                onSelectIndex: (i) => setState(() => selectedIndex = i),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Search (index 2).
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(selectedIndex, equals(2));

    // Slide horizontally from Home (left) across to Library (right).
    final homeCenter = tester.getCenter(find.text('Home'));
    final libraryCenter = tester.getCenter(find.text('Library'));
    final gesture = await tester.startGesture(homeCenter);
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveTo(Offset.lerp(homeCenter, libraryCenter, 0.5)!);
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveTo(libraryCenter);
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(selectedIndex, equals(3));
  });

  testWidgets('LiquidGlassBottomNav respects slidingEnabled = false',
      (tester) async {
    var selectedIndex = 0;
    const tabs = [
      LiquidNavTab(id: 0, label: 'Home', icon: Icons.home_filled),
      LiquidNavTab(id: 1, label: 'Liked', icon: Icons.favorite),
      LiquidNavTab(id: 2, label: 'Search', icon: Icons.search_rounded),
      LiquidNavTab(id: 3, label: 'Library', icon: Icons.library_music),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: SongnestTheme.dark(),
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: LiquidGlassBottomNav(
                items: tabs,
                currentIndex: selectedIndex,
                slidingEnabled: false,
                onSelectIndex: (i) => setState(() => selectedIndex = i),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final homeCenter = tester.getCenter(find.text('Home'));
    final libraryCenter = tester.getCenter(find.text('Library'));
    await tester.dragFrom(homeCenter, libraryCenter - homeCenter);
    await tester.pumpAndSettle();
    expect(selectedIndex, equals(0));

    // Tap still works when sliding is disabled.
    await tester.tap(find.text('Liked'));
    await tester.pumpAndSettle();
    expect(selectedIndex, equals(1));
  });

  testWidgets(
      'AppShell toggles between Liquid Glass and Classic in SettingsSheet and preserves Classic nav',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'songnest-onboarding-done-v1': true,
    });
    final prefs = PrefsStore(await SharedPreferences.getInstance());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(prefs),
          musicApiProvider.overrideWithValue(
            MusicApiClient(
              baseUrlProvider: () => 'http://127.0.0.1:8787',
              clientFactory: () => MockClient((_) async {
                return http.Response(
                  jsonEncode({
                    'backend': 'songnestpy',
                    'authed': false,
                    'yt_dlp': '2026.08.19',
                    'queue_depth': 0,
                    'cooldown_secs': 0,
                  }),
                  200,
                );
              }),
            ),
          ),
        ],
        child: const SongnestApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Liquid Glass bottom nav is active by default.
    expect(find.byType(LiquidGlassBottomNav), findsOneWidget);

    // Slide from Home to Library on the Liquid Glass bottom nav.
    final homeCenter = tester.getCenter(find.text('Home'));
    final libraryCenter = tester.getCenter(find.text('Library'));
    final gesture = await tester.startGesture(homeCenter);
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveTo(libraryCenter);
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Your Library'), findsOneWidget);

    // Open Settings and switch to Classic style.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('SETTINGS'), findsOneWidget);

    final settingsList = find
        .descendant(
          of: find.byType(ListView).last,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Original solid Noir chrome'),
      200,
      scrollable: settingsList,
    );
    await tester.tap(find.text('Original solid Noir chrome'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      prefs.getLiquidGlassConfig().style,
      equals(SongnestSurfaceStyle.classic),
    );
    expect(find.byType(LiquidGlassBottomNav), findsNothing);

    // Switch back to Liquid Glass and confirm it restores immediately.
    await tester.ensureVisible(find.text('Liquid Glass'));
    await tester.pump();
    await tester.tap(find.text('Liquid Glass'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      prefs.getLiquidGlassConfig().style,
      equals(SongnestSurfaceStyle.liquidGlass),
    );
    expect(find.byType(LiquidGlassBottomNav), findsOneWidget);
  });
}
