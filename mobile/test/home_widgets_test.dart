import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/core/native/android_widget_channel.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/features/widgets/home_widget_controller.dart';
import 'package:songnest_mobile/features/widgets/widget_models.dart';
import 'package:songnest_mobile/features/widgets/widget_studio_screen.dart';

class _FakeWidgetChannel extends AndroidWidgetChannel {
  final List<HomeWidgetStyle> pinnedStyles = [];
  int syncCount = 0;
  HomeWidgetConfig? lastConfig;
  HomeWidgetPlaybackSnapshot? lastSnapshot;
  PinWidgetResult pinResult = PinWidgetResult.requested;
  Map<String, int> placedCounts = const {'total': 1, 'aurora': 1};

  final _actions = StreamController<String>.broadcast();

  @override
  Stream<String> get actionStream => _actions.stream;

  @override
  Future<bool> syncState({
    required HomeWidgetConfig config,
    required HomeWidgetPlaybackSnapshot snapshot,
  }) async {
    syncCount++;
    lastConfig = config;
    lastSnapshot = snapshot;
    return true;
  }

  @override
  Future<PinWidgetResult> requestPinWidget(HomeWidgetStyle style) async {
    pinnedStyles.add(style);
    return pinResult;
  }

  @override
  Future<Map<String, int>> getPlacedWidgetCounts() async => placedCounts;
}

void main() {
  test('HomeWidgetConfig round-trips through JSON and PrefsStore', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PrefsStore(await SharedPreferences.getInstance());

    expect(prefs.getHomeWidgetConfig(), HomeWidgetConfig.defaults);

    const custom = HomeWidgetConfig(
      selectedStyle: HomeWidgetStyle.vinyl,
      theme: HomeWidgetTheme.frostedGlass,
      cornerStyle: HomeWidgetCornerStyle.pill,
      accentPreset: HomeWidgetAccentPreset.mintWave,
      fontStyle: HomeWidgetFontStyle.nothingDots,
      progressStyle: HomeWidgetProgressStyle.dotted,
      opacity: 0.72,
      showArtwork: true,
      showArtist: false,
      showProgress: false,
      showLikeButton: true,
      showUpNext: false,
      showTimestamps: false,
    );

    await prefs.setHomeWidgetConfig(custom);
    final loaded = prefs.getHomeWidgetConfig();

    expect(loaded, custom);
    expect(loaded.selectedStyle, HomeWidgetStyle.vinyl);
    expect(loaded.theme, HomeWidgetTheme.frostedGlass);
    expect(loaded.cornerStyle, HomeWidgetCornerStyle.pill);
    expect(loaded.accentPreset, HomeWidgetAccentPreset.mintWave);
    expect(loaded.fontStyle, HomeWidgetFontStyle.nothingDots);
    expect(loaded.progressStyle, HomeWidgetProgressStyle.dotted);
    expect(loaded.opacity, closeTo(0.72, 0.001));
    expect(loaded.showArtist, isFalse);
    expect(loaded.showProgress, isFalse);
    expect(loaded.showUpNext, isFalse);
    expect(loaded.showTimestamps, isFalse);
  });

  test('HomeWidgetConfig clamps out-of-range opacity safely', () {
    final parsedLow = HomeWidgetConfig.fromJson(const {'opacity': 0.05});
    final parsedHigh = HomeWidgetConfig.fromJson(const {'opacity': 5.0});
    expect(parsedLow.opacity, 0.35);
    expect(parsedHigh.opacity, 1.0);
  });

  testWidgets('WidgetStudioScreen switches styles, customizes, and pins widget',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PrefsStore(await SharedPreferences.getInstance());
    final fakeChannel = _FakeWidgetChannel();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(prefs),
          androidWidgetChannelProvider.overrideWithValue(fakeChannel),
        ],
        child: MaterialApp(
          theme: SongnestTheme.dark(),
          home: const Scaffold(
            body: WidgetStudioScreen(topInset: 16, bottomInset: 24),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Default selected style is Bento Deck
    expect(find.text('Add Bento Deck to Home Screen'), findsOneWidget);
    expect(find.text('1 Songnest widget active on your home screen'),
        findsOneWidget);

    // Select Nothing Dots font & verify persistence
    await tester.scrollUntilVisible(
      find.text('Nothing Dots'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Nothing Dots').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nothing Dots').first);
    await tester.pumpAndSettle();
    expect(
      prefs.getHomeWidgetConfig().fontStyle,
      HomeWidgetFontStyle.nothingDots,
    );

    // Scroll back up to switch to Vinyl Disc style
    await tester.scrollUntilVisible(
      find.text('Vinyl Disc'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Vinyl Disc'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vinyl Disc'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add Vinyl Disc to Home Screen'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Add Vinyl Disc to Home Screen'), findsOneWidget);
    expect(prefs.getHomeWidgetConfig().selectedStyle, HomeWidgetStyle.vinyl);

    // Switch surface theme to AMOLED
    await tester.scrollUntilVisible(
      find.text('AMOLED'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('AMOLED'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AMOLED'));
    await tester.pumpAndSettle();
    expect(prefs.getHomeWidgetConfig().theme, HomeWidgetTheme.amoled);

    // Scroll back up and pin Vinyl Disc to home screen
    await tester.scrollUntilVisible(
      find.text('Add Vinyl Disc to Home Screen'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Add Vinyl Disc to Home Screen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Vinyl Disc to Home Screen'));
    await tester.pumpAndSettle();

    expect(fakeChannel.pinnedStyles, [HomeWidgetStyle.vinyl]);
    expect(fakeChannel.syncCount, greaterThanOrEqualTo(1));
  });
}
